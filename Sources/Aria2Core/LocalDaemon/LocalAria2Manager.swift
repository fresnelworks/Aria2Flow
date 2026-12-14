import Foundation

public struct LocalDaemonStatus: Sendable, Equatable {
    public let binaryPath: String?
    public let isRunning: Bool
    public let pid: Int32?
    public let logFileURL: URL
    public let sessionFileURL: URL
    public let configFileURL: URL
}

public actor LocalAria2Manager {
    private let supportDir: URL
    private var managedProcess: Process?

    public init(supportDir: URL = ProfileRepository.defaultSupportDirectory()) {
        self.supportDir = supportDir
    }

    public var sessionFileURL: URL {
        supportDir.appendingPathComponent("aria2.session")
    }

    public var logFileURL: URL {
        supportDir.appendingPathComponent("aria2c.log")
    }

    public var configFileURL: URL {
        supportDir.appendingPathComponent("aria2.conf")
    }

    public func findAria2cBinary(customPath: String = "") -> String? {
        let fm = FileManager.default
        let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && fm.isExecutableFile(atPath: trimmed) {
            return trimmed
        }

        let commonPaths = [
            "/opt/homebrew/bin/aria2c",
            "/usr/local/bin/aria2c",
            "/opt/local/bin/aria2c",
            "/usr/bin/aria2c",
        ]
        for path in commonPaths where fm.isExecutableFile(atPath: path) {
            return path
        }

        // Fallback to user PATH via /usr/bin/env
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        probe.arguments = ["aria2c"]
        let pipe = Pipe()
        probe.standardOutput = pipe
        probe.standardError = Pipe()
        do {
            try probe.run()
            probe.waitUntilExit()
            if probe.terminationStatus == 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !out.isEmpty, fm.isExecutableFile(atPath: out) {
                    return out
                }
            }
        } catch {
            return nil
        }

        return nil
    }

    public func status(customPath: String = "") -> LocalDaemonStatus {
        let running = managedProcess?.isRunning ?? false
        return LocalDaemonStatus(
            binaryPath: findAria2cBinary(customPath: customPath),
            isRunning: running,
            pid: running ? managedProcess?.processIdentifier : nil,
            logFileURL: logFileURL,
            sessionFileURL: sessionFileURL,
            configFileURL: configFileURL
        )
    }

    public func start(
        port: Int = 6800,
        rpcSecret: String = "",
        downloadDir: String,
        customBinaryPath: String = ""
    ) throws -> Int32 {
        if let proc = managedProcess, proc.isRunning {
            return proc.processIdentifier
        }

        guard let binary = findAria2cBinary(customPath: customBinaryPath) else {
            throw Aria2Error.localDaemonError("aria2c not found. Install it with: brew install aria2")
        }

        let fm = FileManager.default
        try fm.createDirectory(at: supportDir, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: sessionFileURL.path) {
            fm.createFile(atPath: sessionFileURL.path, contents: nil)
        }
        if !fm.fileExists(atPath: configFileURL.path) {
            let defaultConf = """
            # Aria2Flow managed local aria2c configuration
            enable-rpc=true
            rpc-allow-origin-all=true
            rpc-listen-all=false
            continue=true
            max-concurrent-downloads=5
            split=8
            max-connection-per-server=8
            min-split-size=10M
            file-allocation=none
            save-session-interval=60
            """
            try defaultConf.write(to: configFileURL, atomically: true, encoding: .utf8)
        }

        var args = [
            "--conf-path=\(configFileURL.path)",
            "--rpc-listen-port=\(port)",
            "--dir=\(downloadDir.isEmpty ? (NSHomeDirectory() + "/Downloads") : downloadDir)",
            "--input-file=\(sessionFileURL.path)",
            "--save-session=\(sessionFileURL.path)",
            "--log-level=notice",
            "--log=\(logFileURL.path)",
        ]
        if !rpcSecret.isEmpty {
            args.append("--rpc-secret=\(rpcSecret)")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = args
        process.currentDirectoryURL = supportDir
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            throw Aria2Error.localDaemonError("Failed to start aria2c: \(error.localizedDescription)")
        }

        self.managedProcess = process
        return process.processIdentifier
    }

    public func stop() {
        guard let proc = managedProcess else { return }
        if proc.isRunning {
            proc.terminate()
            proc.waitUntilExit()
        }
        managedProcess = nil
    }

    public func readRecentLog(maxBytes: Int = 16_384) -> String {
        guard let data = try? Data(contentsOf: logFileURL) else {
            return ""
        }
        let slice = data.count > maxBytes ? data.suffix(maxBytes) : data
        return String(data: slice, encoding: .utf8) ?? ""
    }
}
