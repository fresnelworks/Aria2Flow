import Aria2Core
import Foundation
import XCTest

final class BundledAria2cDiscoveryTests: XCTestCase {
    func testBundledHelperTakesPrecedenceOverSystemAndCustomOverridesBundled() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("Aria2FlowBundleTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }

        let fakeApp = tmp.appendingPathComponent("Aria2Flow.app", isDirectory: true)
        let helpersDir = fakeApp.appendingPathComponent("Contents/Helpers", isDirectory: true)
        try fm.createDirectory(at: helpersDir, withIntermediateDirectories: true)

        let bundledBin = helpersDir.appendingPathComponent("aria2c")
        try "#!/bin/sh\necho bundled\n".write(to: bundledBin, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bundledBin.path)

        let customBin = tmp.appendingPathComponent("custom-aria2c")
        try "#!/bin/sh\necho custom\n".write(to: customBin, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: customBin.path)

        let manager = LocalAria2Manager()
        let detectedBundled = await manager.bundledAria2cPath(bundleURL: fakeApp)
        let detectedDefault = await manager.findAria2cBinary(customPath: "", bundleURL: fakeApp)
        let detectedCustom = await manager.findAria2cBinary(customPath: customBin.path, bundleURL: fakeApp)
        XCTAssertEqual(detectedBundled, bundledBin.path)
        XCTAssertEqual(detectedDefault, bundledBin.path)
        XCTAssertEqual(detectedCustom, customBin.path)
    }
}
