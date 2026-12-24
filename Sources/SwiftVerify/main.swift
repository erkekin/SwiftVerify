import Foundation
import MachOReader
import ARM64Extractor
import LeanBridge

@main
struct SwiftVerifyCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first else {
            printUsage()
            exit(1)
        }

        do {
            switch command {
            case "inspect":
                try runInspect(args: Array(args.dropFirst()))
            case "functions":
                try runFunctions(args: Array(args.dropFirst()))
            case "extract":
                try runExtract(args: Array(args.dropFirst()))
            case "--help", "-h", "help":
                printUsage()
            default:
                fputs("Unknown command: \(command)\n\n", stderr)
                printUsage()
                exit(1)
            }
        } catch {
            fputs("Error: \(error)\n", stderr)
            exit(1)
        }
    }

    static func printUsage() {
        print("""
        SwiftVerify — Formal Verification of Compiled Swift ARM64 Machine Code

        Usage:
          swift-verify inspect <binary-or-ipa> [--dsym <path>] [--json]
          swift-verify functions <binary-or-ipa> [--dsym <path>] [--json]
          swift-verify extract <binary-or-ipa> --function <name> [--dsym <path>] [--json]
          swift-verify verify <binary-or-ipa> --function <name> --spec <spec.lean> [--dsym <path>] [--json] [--report <path>]
          swift-verify verify-all <binary-or-ipa> --spec-dir <dir> [--dsym <path>] [--json] [--report <path>]
        """)
    }

    static func loadTarget(path: String, dsymPath: String?) throws -> (MachOBinary, IPAContents?) {
        let ipaLoader = IPALoader()
        if ipaLoader.isIPA(path: path) {
            let ipa = try ipaLoader.extract(ipaPath: path, dsymPath: dsymPath)
            let bin = try MachOParser().parse(path: ipa.executableURL.path, dsymPath: dsymPath)
            return (bin, ipa)
        } else {
            let bin = try MachOParser().parse(path: path, dsymPath: dsymPath)
            return (bin, nil)
        }
    }

    static func optionValue(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    static func runInspect(args: [String]) throws {
        guard let targetPath = args.first, !targetPath.hasPrefix("-") else {
            fputs("Usage: swift-verify inspect <binary-or-ipa> [--dsym <path>] [--json]\n", stderr)
            exit(1)
        }
        let dsym = optionValue("--dsym", in: args)
        let asJSON = args.contains("--json")
        let (binary, ipa) = try loadTarget(path: targetPath, dsymPath: dsym)
        defer { ipa?.cleanup() }

        let extractor = ARM64FunctionExtractor()
        let functions = (try? extractor.listFunctions(in: binary)) ?? []

        if asJSON {
            struct InspectJSON: Codable {
                let path: String
                let format: String
                let fileType: String
                let architecture: String
                let universal: Bool
                let uuid: String?
                let sha256: String
                let bundleIdentifier: String?
                let executableName: String?
                let sections: [MachOSection]
                let functionCount: Int
            }
            let payload = InspectJSON(
                path: targetPath,
                format: ipa != nil ? "ipa+mach-o" : "mach-o",
                fileType: binary.fileTypeDescription,
                architecture: binary.architecture,
                universal: binary.isUniversal,
                uuid: binary.uuid,
                sha256: binary.sha256,
                bundleIdentifier: ipa?.bundleIdentifier,
                executableName: ipa?.executableName,
                sections: binary.sections,
                functionCount: functions.count
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(payload), as: UTF8.self))
        } else {
            print("SwiftVerify Inspect")
            print("---------------------------------------")
            print("Target:       \(targetPath)")
            if let ipa = ipa {
                print("Container:    IPA (\(ipa.appBundleURL.lastPathComponent))")
                if let bid = ipa.bundleIdentifier { print("Bundle ID:    \(bid)") }
                print("Executable:   \(ipa.executableName)")
            }
            print("Format:       \(binary.fileTypeDescription)")
            print("Architecture: \(binary.architecture.uppercased())\(binary.isUniversal ? " (universal slice)" : " (thin)")")
            if let uuid = binary.uuid { print("UUID:         \(uuid)") }
            print("SHA-256:      \(binary.sha256)")
            print("Sections:     \(binary.sections.count)")
            for sec in binary.sections where sec.isExecutable {
                print(String(format: "  - %@,%@ @ 0x%llx (%llu bytes)", sec.segmentName, sec.sectionName, sec.address, sec.size))
            }
            print("Symbols:      \(binary.symbols.count) (functions in __text: \(functions.count))")
        }
    }

    static func runFunctions(args: [String]) throws {
        guard let targetPath = args.first, !targetPath.hasPrefix("-") else {
            fputs("Usage: swift-verify functions <binary-or-ipa> [--dsym <path>] [--json]\n", stderr)
            exit(1)
        }
        let dsym = optionValue("--dsym", in: args)
        let asJSON = args.contains("--json")
        let (binary, ipa) = try loadTarget(path: targetPath, dsymPath: dsym)
        defer { ipa?.cleanup() }

        let functions = try ARM64FunctionExtractor().listFunctions(in: binary)
        if asJSON {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(functions), as: UTF8.self))
        } else {
            for fn in functions {
                print(String(format: "0x%016llx  %4d B  %-20@  %@", fn.address, fn.size, fn.shortName as NSString, fn.demangledName as NSString))
            }
        }
    }

    static func runExtract(args: [String]) throws {
        guard let targetPath = args.first, !targetPath.hasPrefix("-") else {
            fputs("Usage: swift-verify extract <binary-or-ipa> --function <name> [--dsym <path>] [--json]\n", stderr)
            exit(1)
        }
        guard let fnName = optionValue("--function", in: args) else {
            fputs("Missing required option: --function <name>\n", stderr)
            exit(1)
        }
        let dsym = optionValue("--dsym", in: args)
        let (binary, ipa) = try loadTarget(path: targetPath, dsymPath: dsym)
        defer { ipa?.cleanup() }

        let extracted = try ARM64FunctionExtractor().extractFunction(named: fnName, from: binary)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(extracted), as: UTF8.self))
    }
}
