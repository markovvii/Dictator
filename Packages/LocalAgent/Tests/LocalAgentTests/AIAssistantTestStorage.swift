import Foundation
#if os(Windows)
import PlatformServices
import XCTest
#endif
@testable import LocalAgent

enum AIAssistantTestStorage {
    @discardableResult
    static func configure(_ directory: URL) -> URL {
        AIAssistantStorageLog.setSink { _ in }
        AIAssistantEncryptedStorage.configure(rootDirectory: directory, key: Data(repeating: 0x31, count: 32), legacyPreferences: nil)
        AIAssistantEncryptedStorage.setLocked(false)
        return directory
    }

    static func denyWrites(in folder: URL, mode: Int = 0o500) throws -> () throws -> Void {
        #if os(Windows)
        guard PlatformFiles.kind(folder) == .directory else { throw CocoaError(.fileNoSuchFile) }
        let backup = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".acl")
        let probe = folder.appendingPathComponent(".probe-" + UUID().uuidString)
        let systemRoot = ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows"
        func icacls(_ arguments: [String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: systemRoot).appendingPathComponent("System32/icacls.exe")
            process.currentDirectoryURL = folder.deletingLastPathComponent()
            process.arguments = arguments + ["/Q"]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        }

        // Save just this test directory. Deny adding entries without changing children's permissions.
        let name = folder.lastPathComponent
        try icacls([name, "/save", backup.displayPath])
        var active = true
        func restore() throws {
            guard active else { return }
            try icacls([".", "/restore", backup.displayPath])
            active = false
            try FileManager.default.removeItem(at: backup)
            try Data().write(to: probe)
            try FileManager.default.removeItem(at: probe)
        }
        do {
            try icacls([name, "/deny", "*S-1-1-0:(WD,AD)"])
            XCTAssertThrowsError(try Data().write(to: probe))
            return restore
        } catch {
            try restore()
            throw error
        }
        #else
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.path)
        return { try FileManager.default.setAttributes([.posixPermissions: mode | 0o200], ofItemAtPath: folder.path) }
        #endif
    }
}

extension Data {
    init(assistantContentsOf file: URL) throws {
        self = try AIAssistantEncryptedStorage.read(from: file)
    }

    func writeAssistantFixture(to file: URL) throws {
        try AIAssistantEncryptedStorage.write(self, to: file)
    }
}

extension String {
    init(assistantContentsOf file: URL, encoding: String.Encoding) throws {
        let data = try AIAssistantEncryptedStorage.read(from: file)
        guard let string = String(data: data, encoding: encoding) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        self = string
    }
}
