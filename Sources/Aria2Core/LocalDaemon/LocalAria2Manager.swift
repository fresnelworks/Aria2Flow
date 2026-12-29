import Darwin
import Foundation

public struct LocalDaemonStatus: Sendable, Equatable {
    public let binaryPath: String?
    public let isRunning: Bool
    public let pid: Int32?
    public let logFileURL: URL
    public let sessionFileURL: URL
    public let configFileURL: URL
}

private final class ManagedProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?

    func get() -> Process? {
        lock.lock()
        defer { lock.unlock() }
        return process
    }

    func set(_ newProcess: Process?) {
        lock.lock()
        defer { lock.unlock() }
        process = newProcess
    }

    func takeAndTerminate(gracefulTimeoutSeconds: TimeInterval = 2.0) {
        lock.lock()
        let proc = process
        process = nil
        lock.unlock()
        guard let proc, proc.isRunning else { return }

        proc.terminate()
        if waitForExit(proc, timeout: gracefulTimeoutSeconds) {
            return
        }
        // aria2c treats a second SIGTERM as immediate shutdown while still flushing session state.
        if proc.isRunning {
            proc.terminate()
            if waitForExit(proc, timeout: 1.0) {
                return
            }
        }
        if proc.isRunning {
            _ = Darwin.kill(proc.processIdentifier, SIGKILL)
            _ = waitForExit(proc, timeout: 0.5)
        }
    }

    private func waitForExit(_ proc: Process, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while proc.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        return !proc.isRunning
    }
}

public actor LocalAria2Manager {
    private let supportDir: URL
    private let processBox = ManagedProcessBox()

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

    public func bundledAria2cPath(bundleURL: URL = Bundle.main.bundleURL) -> String? {
        let fm = FileManager.default
        let candidates = [
            bundleURL.appendingPathComponent("Contents/Helpers/aria2c").path,
            bundleURL.appendingPathComponent("Contents/Resources/bin/aria2c").path,
            bundleURL.appendingPathComponent("Contents/MacOS/aria2c").path,
        ]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    public func findAria2cBinary(customPath: String = "", bundleURL: URL = Bundle.main.bundleURL) -> String? {
        let fm = FileManager.default
        let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && fm.isExecutableFile(atPath: trimmed) {
            return trimmed
        }

        if let bundled = bundledAria2cPath(bundleURL: bundleURL) {
            return bundled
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
        let proc = processBox.get()
        let running = proc?.isRunning ?? false
        return LocalDaemonStatus(
            binaryPath: findAria2cBinary(customPath: customPath),
            isRunning: running,
            pid: running ? proc?.processIdentifier : nil,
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
        if let proc = processBox.get(), proc.isRunning {
            return proc.processIdentifier
        }

        guard let binary = findAria2cBinary(customPath: customBinaryPath) else {
            throw Aria2Error.localDaemonError(
                "Local aria2c engine is not installed. Connect to a remote aria2 server, or install aria2 locally (brew install aria2)."
            )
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
        let osslModulesDir = URL(fileURLWithPath: binary)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Frameworks/aria2-libs/ossl-modules")
        if fm.fileExists(atPath: osslModulesDir.path) {
            var env = ProcessInfo.processInfo.environment
            env["OPENSSL_MODULES"] = osslModulesDir.path
            process.environment = env
        }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            throw Aria2Error.localDaemonError("Failed to start aria2c: \(error.localizedDescription)")
        }

        processBox.set(process)
        return process.processIdentifier
    }

    public func stop() {
        processBox.takeAndTerminate()
    }

    /// Synchronous shutdown helper safe to call from `applicationWillTerminate`.
    nonisolated public func terminateSynchronouslyIfRunning() {
        processBox.takeAndTerminate()
    }

    public func readRecentLog(maxBytes: Int = 32_768) -> String {
        guard let data = try? Data(contentsOf: logFileURL) else {
            return ""
        }
        var slice = data.count > maxBytes ? data.suffix(maxBytes) : data
        if data.count > maxBytes {
            // Advance past any leading UTF-8 continuation bytes so slicing mid-character never blanks the log.
            while let first = slice.first, (first & 0xC0) == 0x80 {
                slice = slice.dropFirst()
            }
        }
        return String(decoding: slice, as: UTF8.self)
    }

    public func readConfig() -> String {
        (try? String(contentsOf: configFileURL, encoding: .utf8)) ?? ""
    }

    public func clearLog() {
        try? Data().write(to: logFileURL, options: .atomic)
    }
}
