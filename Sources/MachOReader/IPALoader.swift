import Foundation

public struct IPAContents: Sendable {
    public let ipaPath: String
    public let extractedDir: URL
    public let appBundleURL: URL
    public let executableURL: URL
    public let bundleIdentifier: String?
    public let bundleName: String?
    public let executableName: String
    public let dsymPath: String?

    public func cleanup() {
        try? FileManager.default.removeItem(at: extractedDir)
    }
}

public struct IPALoader: Sendable {
    public init() {}

    public func isIPA(path: String) -> Bool {
        path.lowercased().hasSuffix(".ipa")
    }

    public func extract(ipaPath: String, dsymPath: String? = nil) throws -> IPAContents {
        guard FileManager.default.fileExists(atPath: ipaPath) else {
            throw MachOError.fileNotFound(ipaPath)
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("swift-verify-ipa-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-q", ipaPath, "-d", tempDir.path]
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()

        guard proc.terminationStatus == 0 else {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            try? FileManager.default.removeItem(at: tempDir)
            throw MachOError.ipaExtractionFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let payloadDir = tempDir.appendingPathComponent("Payload")
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: payloadDir.path),
              let appName = entries.first(where: { $0.hasSuffix(".app") }) else {
            try? FileManager.default.removeItem(at: tempDir)
            throw MachOError.ipaExtractionFailed("No .app bundle found under Payload/")
        }

        let appBundleURL = payloadDir.appendingPathComponent(appName)
        let infoPlistURL = appBundleURL.appendingPathComponent("Info.plist")
        guard let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
            try? FileManager.default.removeItem(at: tempDir)
            throw MachOError.invalidPlist("Could not read Info.plist at \(infoPlistURL.path)")
        }

        guard let execName = plist["CFBundleExecutable"] as? String, !execName.isEmpty else {
            try? FileManager.default.removeItem(at: tempDir)
            throw MachOError.invalidPlist("Missing CFBundleExecutable in Info.plist")
        }

        let executableURL = appBundleURL.appendingPathComponent(execName)
        guard FileManager.default.fileExists(atPath: executableURL.path) else {
            try? FileManager.default.removeItem(at: tempDir)
            throw MachOError.fileNotFound(executableURL.path)
        }

        return IPAContents(
            ipaPath: ipaPath,
            extractedDir: tempDir,
            appBundleURL: appBundleURL,
            executableURL: executableURL,
            bundleIdentifier: plist["CFBundleIdentifier"] as? String,
            bundleName: plist["CFBundleName"] as? String,
            executableName: execName,
            dsymPath: dsymPath
        )
    }
}
