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
            case "verify":
                try runVerify(args: Array(args.dropFirst()))
            case "verify-all":
                try runVerifyAll(args: Array(args.dropFirst()))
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
          swift-verify verify <binary-or-ipa> --function <name> --spec <spec.lean> [--dsym <path>] [--lean-dir <dir>] [--json] [--report <path>]
          swift-verify verify-all <binary-or-ipa> --spec-dir <dir> [--dsym <path>] [--lean-dir <dir>] [--json] [--report <path>]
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

    static func runVerify(args: [String]) throws {
        guard let targetPath = args.first, !targetPath.hasPrefix("-") else {
            fputs("Usage: swift-verify verify <binary-or-ipa> --function <name> --spec <spec.lean> [--dsym <path>] [--json] [--report <path>]\n", stderr)
            exit(1)
        }
        guard let fnName = optionValue("--function", in: args),
              let specPath = optionValue("--spec", in: args) else {
            fputs("Missing required options: --function <name> and --spec <spec.lean>\n", stderr)
            exit(1)
        }
        let dsym = optionValue("--dsym", in: args)
        let leanDir = optionValue("--lean-dir", in: args)
        let reportPath = optionValue("--report", in: args)
        let asJSON = args.contains("--json")

        let (binary, ipa) = try loadTarget(path: targetPath, dsymPath: dsym)
        defer { ipa?.cleanup() }

        let extracted = try ARM64FunctionExtractor().extractFunction(named: fnName, from: binary)
        let verifier = LeanVerifier(leanProjectDir: leanDir)
        let report = verifier.verify(
            binary: binary,
            displayBinaryPath: targetPath,
            extracted: extracted,
            specPath: specPath
        )

        if let rp = reportPath {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(report)
            let url = URL(fileURLWithPath: rp)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }

        if asJSON {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(report), as: UTF8.self))
        } else {
            printHumanReport(report)
        }

        if report.status != .verified {
            exit(2)
        }
    }

    static func runVerifyAll(args: [String]) throws {
        guard let targetPath = args.first, !targetPath.hasPrefix("-") else {
            fputs("Usage: swift-verify verify-all <binary-or-ipa> --spec-dir <dir> [--dsym <path>] [--json] [--report <path>]\n", stderr)
            exit(1)
        }
        guard let specDir = optionValue("--spec-dir", in: args) else {
            fputs("Missing required option: --spec-dir <dir>\n", stderr)
            exit(1)
        }
        let dsym = optionValue("--dsym", in: args)
        let leanDir = optionValue("--lean-dir", in: args)
        let reportPath = optionValue("--report", in: args)
        let asJSON = args.contains("--json")

        let (binary, ipa) = try loadTarget(path: targetPath, dsymPath: dsym)
        defer { ipa?.cleanup() }

        let entries = try FileManager.default.contentsOfDirectory(atPath: specDir)
            .filter { $0.hasSuffix(".lean") }
            .sorted()

        let extractor = ARM64FunctionExtractor()
        let verifier = LeanVerifier(leanProjectDir: leanDir)
        var reports: [VerificationReport] = []

        for file in entries {
            let fullSpecPath = URL(fileURLWithPath: specDir).appendingPathComponent(file).path
            // Convention: Double.lean -> double, IsEven.lean -> isEven
            let base = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
            let fnName = base.prefix(1).lowercased() + base.dropFirst()
            let extracted = try extractor.extractFunction(named: fnName, from: binary)
            let report = verifier.verify(
                binary: binary,
                displayBinaryPath: targetPath,
                extracted: extracted,
                specPath: fullSpecPath
            )
            reports.append(report)
        }

        if let rp = reportPath {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(reports)
            let url = URL(fileURLWithPath: rp)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }

        if asJSON {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(reports), as: UTF8.self))
        } else {
            for r in reports {
                printHumanReport(r)
                print("")
            }
            let passed = reports.filter { $0.status == .verified }.count
            print("Summary: \(passed)/\(reports.count) functions VERIFIED")
        }

        if reports.contains(where: { $0.status != .verified }) {
            exit(2)
        }
    }

    static func printHumanReport(_ r: VerificationReport) {
        let passFail: (Bool) -> String = { $0 ? "PASS" : "FAIL" }
        print("SwiftVerify")
        print("---------------------------------------")
        print("Binary: \(URL(fileURLWithPath: r.binaryPath).lastPathComponent)")
        print("Format: \(r.format)")
        print("Architecture: \(r.architecture)")
        print("Function: \(r.function)")
        print("Address: \(r.functionAddress)")
        print("Instruction count: \(r.instructionCount)")
        print("Input width: \(r.inputWidthBits) bits")
        print("")
        print("Machine code extracted: \(passFail(r.checks.machineCodeExtracted))")
        print("Instruction decoding: \(passFail(r.checks.instructionDecoding))")
        print("Symbolic execution: \(passFail(r.checks.symbolicExecution))")
        print("Lean proof checking: \(passFail(r.checks.leanProofChecking))")
        print("")
        print("Result: \(r.status.rawValue)")
        if !r.axiomsUsed.isEmpty {
            print("Axioms: [\(r.axiomsUsed.joined(separator: ", "))]")
        }
        if let ce = r.counterexample {
            print("Counterexample: \(ce)")
        }
        if let reason = r.failureReason {
            print("Detail: \(reason)")
        }
        print("Duration: \(r.durationMs) ms")
        print("")
        print("Property:")
        print(r.propertyDescription)
    }
}
