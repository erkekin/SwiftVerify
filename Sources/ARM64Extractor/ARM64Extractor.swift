import Foundation
import MachOReader

public enum ExtractionError: Error, CustomStringConvertible, Sendable {
    case functionNotFound(String)
    case ambiguousFunction(String, matches: [String])
    case invalidInstructionAlignment(UInt64, Int)
    case emptyFunction(String)
    case readFailed(String)

    public var description: String {
        switch self {
        case .functionNotFound(let name):
            return "Function '\(name)' not found in binary symbol table."
        case .ambiguousFunction(let name, let matches):
            return "Function '\(name)' is ambiguous. Matches:\n" + matches.map { "  - \($0)" }.joined(separator: "\n")
        case .invalidInstructionAlignment(let addr, let size):
            return String(format: "Invalid ARM64 alignment at 0x%llx (size %d bytes)", addr, size)
        case .emptyFunction(let name):
            return "Extracted 0 bytes for function '\(name)'."
        case .readFailed(let msg):
            return "Failed to read function bytes: \(msg)"
        }
    }
}

public struct FunctionInfo: Sendable, Codable {
    public let mangledName: String
    public let demangledName: String
    public let shortName: String
    public let address: UInt64
    public let size: Int
}

public struct ExtractedInstruction: Sendable, Codable {
    public let address: String
    public let encoding: String
    public let assembly: String
}

public struct ExtractedFunction: Sendable, Codable {
    public let function: String
    public let mangledSymbol: String
    public let demangledSymbol: String
    public let architecture: String
    public let format: String
    public let address: String
    public let addressValue: UInt64
    public let sizeBytes: Int
    public let bytes: [String]
    public let words: [UInt32]
    public let instructions: [ExtractedInstruction]
}

public struct ARM64FunctionExtractor: Sendable {
    public init() {}

    /// List all functions located in the executable `__TEXT,__text` section.
    public func listFunctions(in binary: MachOBinary) throws -> [FunctionInfo] {
        guard let textSec = binary.textSection else {
            throw MachOError.missingTextSection
        }
        let textStart = textSec.address
        let textEnd = textSec.address + textSec.size

        // Filter symbols inside __TEXT,__text
        let textSyms = binary.symbols
            .filter { $0.address >= textStart && $0.address < textEnd }
            .sorted { $0.address < $1.address }

        // Deduplicate by address (keep first external or Swift symbol)
        var deduped: [MachOSymbol] = []
        for sym in textSyms {
            if let last = deduped.last, last.address == sym.address {
                if !last.name.hasPrefix("_$s") && sym.name.hasPrefix("_$s") {
                    deduped[deduped.count - 1] = sym
                }
            } else {
                deduped.append(sym)
            }
        }

        // Collect all known boundary addresses (symbols + LC_FUNCTION_STARTS + textEnd)
        var boundaries = Set<UInt64>()
        boundaries.insert(textEnd)
        for s in deduped { boundaries.insert(s.address) }
        for f in binary.functionStarts where f >= textStart && f <= textEnd {
            boundaries.insert(f)
        }
        let sortedBoundaries = boundaries.sorted()

        let demangledMap = batchDemangle(deduped.map { $0.name })

        var result: [FunctionInfo] = []
        for sym in deduped {
            let nextBoundary = sortedBoundaries.first(where: { $0 > sym.address }) ?? textEnd
            let size = Int(nextBoundary - sym.address)
            let demangled = demangledMap[sym.name] ?? sym.name
            let shortName = Self.extractShortName(demangled: demangled, mangled: sym.name)
            result.append(FunctionInfo(
                mangledName: sym.name,
                demangledName: demangled,
                shortName: shortName,
                address: sym.address,
                size: size
            ))
        }
        return result
    }

    public func extractFunction(named query: String, from binary: MachOBinary) throws -> ExtractedFunction {
        let functions = try listFunctions(in: binary)

        // 1. Exact match on mangled name or full demangled name
        var matches = functions.filter {
            $0.mangledName == query ||
            $0.demangledName == query ||
            $0.mangledName == "_\(query)"
        }

        // 2. Match on short name (e.g. "double") or module-qualified short name ("SwiftFunctionsLib.double")
        if matches.isEmpty {
            matches = functions.filter { fn in
                fn.shortName == query ||
                fn.demangledName.hasPrefix("\(query)(") ||
                fn.demangledName.contains(".\(query)(")
            }
        }

        if matches.isEmpty {
            throw ExtractionError.functionNotFound(query)
        }
        if matches.count > 1 {
            // Prefer exact shortName match on non-generic user function if unambiguous
            let exactShort = matches.filter { $0.shortName == query && !$0.demangledName.contains("generic specialization") }
            if exactShort.count == 1 {
                matches = exactShort
            } else {
                throw ExtractionError.ambiguousFunction(query, matches: matches.map { "\($0.demangledName) [\($0.mangledName)]" })
            }
        }

        let target = matches[0]
        guard target.size > 0 else {
            throw ExtractionError.emptyFunction(query)
        }
        guard target.address % 4 == 0 && target.size % 4 == 0 else {
            throw ExtractionError.invalidInstructionAlignment(target.address, target.size)
        }

        guard let rawData = binary.readBytes(atAddress: target.address, count: target.size) else {
            throw ExtractionError.readFailed("Could not read \(target.size) bytes at 0x\(String(target.address, radix: 16))")
        }

        let byteHex = rawData.map { String(format: "%02x", $0) }
        var words: [UInt32] = []
        let count = rawData.count / 4
        words.reserveCapacity(count)
        for i in 0..<count {
            let off = i * 4
            let w = UInt32(rawData[off]) |
                    (UInt32(rawData[off + 1]) << 8) |
                    (UInt32(rawData[off + 2]) << 16) |
                    (UInt32(rawData[off + 3]) << 24)
            words.append(w)
        }

        // Trim trailing padding NOPs (0xd503201f) or zero padding after the final RET if any
        // Only trim trailing 0x00000000 alignment padding after a RET (0xd65f03c0).
        var trimmedWords = words
        while trimmedWords.count > 1 && trimmedWords.last == 0x00000000 {
            trimmedWords.removeLast()
        }
        let finalByteCount = trimmedWords.count * 4
        let finalBytes = Array(byteHex.prefix(finalByteCount))

        // Obtain human-readable disassembly for inspection only (raw bytes are authoritative)
        let disasmMap = disassembleRange(
            binaryPath: binary.path,
            startAddr: target.address,
            endAddr: target.address + UInt64(finalByteCount)
        )

        var instructions: [ExtractedInstruction] = []
        for (idx, word) in trimmedWords.enumerated() {
            let addr = target.address + UInt64(idx * 4)
            let addrHex = String(format: "0x%llx", addr)
            let encHex = String(format: "0x%08x", word)
            let asm = disasmMap[addr] ?? "<disassembly unavailable>"
            instructions.append(ExtractedInstruction(address: addrHex, encoding: encHex, assembly: asm))
        }

        return ExtractedFunction(
            function: target.shortName,
            mangledSymbol: target.mangledName,
            demangledSymbol: target.demangledName,
            architecture: binary.architecture,
            format: "mach-o",
            address: String(format: "0x%llx", target.address),
            addressValue: target.address,
            sizeBytes: finalByteCount,
            bytes: finalBytes,
            words: trimmedWords,
            instructions: instructions
        )
    }

    public static func extractShortName(demangled: String, mangled: String) -> String {
        // e.g. "SwiftFunctionsLib.double(Swift.UInt64) -> Swift.UInt64" -> "double"
        if let parenIdx = demangled.firstIndex(of: "(") {
            let prefix = String(demangled[..<parenIdx])
            if let dotIdx = prefix.lastIndex(of: ".") {
                return String(prefix[prefix.index(after: dotIdx)...])
            }
            return prefix
        }
        if mangled.hasPrefix("_") {
            return String(mangled.dropFirst())
        }
        return mangled
    }

    private func batchDemangle(_ names: [String]) -> [String: String] {
        let swiftNames = names.filter { $0.hasPrefix("_$s") || $0.hasPrefix("$s") || $0.hasPrefix("_$S") }
        guard !swiftNames.isEmpty else { return [:] }

        let stripped = swiftNames.map { $0.hasPrefix("_") ? String($0.dropFirst()) : $0 }
        let inputText = stripped.joined(separator: "\n") + "\n"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        proc.arguments = ["demangle", "--compact"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
            inPipe.fileHandleForWriting.write(Data(inputText.utf8))
            inPipe.fileHandleForWriting.closeFile()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let outLines = String(decoding: outData, as: UTF8.self)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
            var map: [String: String] = [:]
            for (i, orig) in swiftNames.enumerated() where i < outLines.count {
                if !outLines[i].isEmpty {
                    map[orig] = outLines[i]
                }
            }
            return map
        } catch {
            return [:]
        }
    }

    private func disassembleRange(binaryPath: String, startAddr: UInt64, endAddr: UInt64) -> [UInt64: String] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = [
            "llvm-objdump",
            "-d",
            "--arch=arm64",
            String(format: "--start-address=0x%llx", startAddr),
            String(format: "--stop-address=0x%llx", endAddr),
            binaryPath
        ]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self)
            var result: [UInt64: String] = [:]
            for line in text.split(separator: "\n") {
                // Format: "100001bac: d37ff800    \tlsl\tx0, x0, #1"
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard let colonIdx = trimmed.firstIndex(of: ":") else { continue }
                let addrStr = String(trimmed[..<colonIdx])
                guard let addr = UInt64(addrStr, radix: 16) else { continue }
                let rest = trimmed[trimmed.index(after: colonIdx)...].trimmingCharacters(in: .whitespaces)
                // Skip the 8-hex-char encoding word
                let parts = rest.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
                if parts.count == 2 {
                    let asm = parts[1]
                        .trimmingCharacters(in: .whitespaces)
                        .replacingOccurrences(of: "\t", with: " ")
                    result[addr] = asm
                }
            }
            return result
        } catch {
            return [:]
        }
    }
}
