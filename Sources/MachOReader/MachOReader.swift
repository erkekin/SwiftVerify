import Foundation
import MachO
import CryptoKit

public enum MachOError: Error, CustomStringConvertible, Sendable {
    case fileNotFound(String)
    case invalidMagic(UInt32)
    case unsupportedArchitecture(String)
    case noARM64Slice
    case truncatedFile(String)
    case missingTextSection
    case uuidMismatch(binaryUUID: String, dsymUUID: String)
    case ipaExtractionFailed(String)
    case invalidPlist(String)

    public var description: String {
        switch self {
        case .fileNotFound(let p): return "File not found: \(p)"
        case .invalidMagic(let m): return String(format: "Invalid Mach-O magic: 0x%08x", m)
        case .unsupportedArchitecture(let a): return "Unsupported architecture: \(a)"
        case .noARM64Slice: return "Universal binary contains no ARM64 slice"
        case .truncatedFile(let ctx): return "Truncated Mach-O file while reading \(ctx)"
        case .missingTextSection: return "No executable __TEXT,__text section found"
        case .uuidMismatch(let b, let d): return "dSYM UUID mismatch: binary=\(b) dsym=\(d)"
        case .ipaExtractionFailed(let msg): return "IPA extraction failed: \(msg)"
        case .invalidPlist(let msg): return "Invalid Info.plist: \(msg)"
        }
    }
}

public struct MachOSection: Sendable, Codable {
    public let segmentName: String
    public let sectionName: String
    public let address: UInt64
    public let size: UInt64
    public let fileOffset: UInt32
    public let flags: UInt32

    public var isExecutable: Bool {
        (flags & UInt32(S_ATTR_PURE_INSTRUCTIONS)) != 0 ||
        (flags & UInt32(S_ATTR_SOME_INSTRUCTIONS)) != 0 ||
        (segmentName == "__TEXT" && sectionName == "__text")
    }
}

public struct MachOSymbol: Sendable, Codable {
    public let name: String
    public let address: UInt64
    public let sectionIndex: UInt8
    public let type: UInt8
    public let isExternal: Bool
}

public struct MachOBinary: Sendable {
    public let path: String
    public let isUniversal: Bool
    public let sliceOffset: Int
    public let sliceSize: Int
    public let fileType: UInt32
    public let architecture: String
    public let uuid: String?
    public let sha256: String
    public let textSegmentVMAddr: UInt64
    public let sections: [MachOSection]
    public let symbols: [MachOSymbol]
    public let functionStarts: [UInt64]
    public let sliceData: Data

    public var fileTypeDescription: String {
        switch Int32(fileType) {
        case MH_OBJECT: return "Mach-O Object (.o)"
        case MH_EXECUTE: return "Mach-O Executable"
        case MH_DYLIB: return "Mach-O Dynamic Library"
        case MH_DSYM: return "Mach-O dSYM Companion"
        case MH_BUNDLE: return "Mach-O Bundle"
        default: return "Mach-O (type \(fileType))"
        }
    }

    public var textSection: MachOSection? {
        sections.first { $0.segmentName == "__TEXT" && $0.sectionName == "__text" }
            ?? sections.first { $0.isExecutable }
    }

    /// Read raw bytes from a virtual address range within an executable section.
    public func readBytes(atAddress vmAddr: UInt64, count: Int) -> Data? {
        guard count > 0 else { return Data() }
        for sec in sections {
            if vmAddr >= sec.address && (vmAddr - sec.address) + UInt64(count) <= sec.size {
                let offsetInSec = Int(vmAddr - sec.address)
                let fileOff = Int(sec.fileOffset) + offsetInSec
                guard fileOff >= 0 && fileOff + count <= sliceData.count else { return nil }
                return sliceData.subdata(in: fileOff..<(fileOff + count))
            }
        }
        return nil
    }
}

public struct MachOParser: Sendable {
    public init() {}

    public func parse(path: String, dsymPath: String? = nil) throws -> MachOBinary {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw MachOError.fileNotFound(path)
        }
        let fullData = try Data(contentsOf: url)
        let sha256 = SHA256.hash(data: fullData).map { String(format: "%02x", $0) }.joined()
        var binary = try parseData(fullData, path: path, sha256: sha256)

        if let dsymPath = dsymPath {
            let dsymBinary = try parseDSYM(path: dsymPath)
            if let binUUID = binary.uuid, let dsymUUID = dsymBinary.uuid, binUUID != dsymUUID {
                throw MachOError.uuidMismatch(binaryUUID: binUUID, dsymUUID: dsymUUID)
            }
            // Merge symbols from dSYM (preferring dSYM symbols if binary was stripped)
            var merged = binary.symbols
            let existingKeys = Set(merged.map { "\($0.address):\($0.name)" })
            for sym in dsymBinary.symbols where !existingKeys.contains("\(sym.address):\(sym.name)") {
                merged.append(sym)
            }
            binary = MachOBinary(
                path: binary.path,
                isUniversal: binary.isUniversal,
                sliceOffset: binary.sliceOffset,
                sliceSize: binary.sliceSize,
                fileType: binary.fileType,
                architecture: binary.architecture,
                uuid: binary.uuid,
                sha256: binary.sha256,
                textSegmentVMAddr: binary.textSegmentVMAddr,
                sections: binary.sections,
                symbols: merged,
                functionStarts: binary.functionStarts,
                sliceData: binary.sliceData
            )
        }

        return binary
    }

    private func parseDSYM(path: String) throws -> MachOBinary {
        var resolved = path
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
            // Look inside Contents/Resources/DWARF/
            let dwarfDir = URL(fileURLWithPath: path)
                .appendingPathComponent("Contents/Resources/DWARF")
            if let entries = try? FileManager.default.contentsOfDirectory(atPath: dwarfDir.path),
               let first = entries.first {
                resolved = dwarfDir.appendingPathComponent(first).path
            }
        }
        return try parse(path: resolved, dsymPath: nil)
    }

    public func parseData(_ fullData: Data, path: String, sha256: String) throws -> MachOBinary {
        guard fullData.count >= 4 else {
            throw MachOError.truncatedFile("magic")
        }

        let magic = readUInt32(fullData, at: 0)
        let sliceOffset: Int
        let sliceSize: Int
        let isUniversal: Bool

        switch magic {
        case FAT_MAGIC, FAT_CIGAM:
            isUniversal = true
            let swapped = (magic == FAT_CIGAM)
            guard fullData.count >= 8 else { throw MachOError.truncatedFile("fat_header") }
            let nfat = swapped ? readUInt32BE(fullData, at: 4) : readUInt32(fullData, at: 4)
            var found: (Int, Int)? = nil
            for i in 0..<Int(nfat) {
                let off = 8 + i * 20
                guard off + 20 <= fullData.count else { throw MachOError.truncatedFile("fat_arch") }
                let cputype = Int32(bitPattern: swapped ? readUInt32BE(fullData, at: off) : readUInt32(fullData, at: off))
                let sliceOff = Int(swapped ? readUInt32BE(fullData, at: off + 8) : readUInt32(fullData, at: off + 8))
                let sliceSz = Int(swapped ? readUInt32BE(fullData, at: off + 12) : readUInt32(fullData, at: off + 12))
                if cputype == CPU_TYPE_ARM64 {
                    found = (sliceOff, sliceSz)
                    break
                }
            }
            guard let (off, sz) = found else { throw MachOError.noARM64Slice }
            sliceOffset = off
            sliceSize = sz

        case FAT_MAGIC_64, FAT_CIGAM_64:
            isUniversal = true
            let swapped = (magic == FAT_CIGAM_64)
            guard fullData.count >= 8 else { throw MachOError.truncatedFile("fat_header_64") }
            let nfat = swapped ? readUInt32BE(fullData, at: 4) : readUInt32(fullData, at: 4)
            var found: (Int, Int)? = nil
            for i in 0..<Int(nfat) {
                let off = 8 + i * 32
                guard off + 32 <= fullData.count else { throw MachOError.truncatedFile("fat_arch_64") }
                let cputype = Int32(bitPattern: swapped ? readUInt32BE(fullData, at: off) : readUInt32(fullData, at: off))
                let sliceOff = Int(swapped ? readUInt64BE(fullData, at: off + 8) : readUInt64(fullData, at: off + 8))
                let sliceSz = Int(swapped ? readUInt64BE(fullData, at: off + 16) : readUInt64(fullData, at: off + 16))
                if cputype == CPU_TYPE_ARM64 {
                    found = (sliceOff, sliceSz)
                    break
                }
            }
            guard let (off, sz) = found else { throw MachOError.noARM64Slice }
            sliceOffset = off
            sliceSize = sz

        case MH_MAGIC_64:
            isUniversal = false
            sliceOffset = 0
            sliceSize = fullData.count

        default:
            throw MachOError.invalidMagic(magic)
        }

        guard sliceOffset >= 0 && sliceOffset + sliceSize <= fullData.count else {
            throw MachOError.truncatedFile("ARM64 slice")
        }
        let data = fullData.subdata(in: sliceOffset..<(sliceOffset + sliceSize))
        guard data.count >= 32 else { throw MachOError.truncatedFile("mach_header_64") }

        let mhMagic = readUInt32(data, at: 0)
        guard mhMagic == MH_MAGIC_64 else { throw MachOError.invalidMagic(mhMagic) }

        let cputype = Int32(bitPattern: readUInt32(data, at: 4))
        guard cputype == CPU_TYPE_ARM64 else {
            throw MachOError.unsupportedArchitecture("cputype=\(cputype) (expected ARM64)")
        }

        let fileType = readUInt32(data, at: 12)
        let ncmds = Int(readUInt32(data, at: 16))

        var sections: [MachOSection] = []
        var symbols: [MachOSymbol] = []
        var uuid: String? = nil
        var textSegmentVMAddr: UInt64 = 0
        var funcStartsOffset: Int? = nil
        var funcStartsSize: Int? = nil

        var cursor = 32
        for _ in 0..<ncmds {
            guard cursor + 8 <= data.count else { throw MachOError.truncatedFile("load_command") }
            let cmd = readUInt32(data, at: cursor)
            let cmdsize = Int(readUInt32(data, at: cursor + 4))
            guard cmdsize >= 8 && cursor + cmdsize <= data.count else {
                throw MachOError.truncatedFile("load_command payload")
            }

            switch Int32(bitPattern: cmd) {
            case LC_SEGMENT_64:
                guard cmdsize >= 72 else { break }
                let segName = readFixedString(data, at: cursor + 8, maxLen: 16)
                let vmaddr = readUInt64(data, at: cursor + 24)
                let nsects = Int(readUInt32(data, at: cursor + 64))
                if segName == "__TEXT" {
                    textSegmentVMAddr = vmaddr
                }
                var secCursor = cursor + 72
                for _ in 0..<nsects {
                    guard secCursor + 80 <= cursor + cmdsize else { break }
                    let sectName = readFixedString(data, at: secCursor, maxLen: 16)
                    let segOfSect = readFixedString(data, at: secCursor + 16, maxLen: 16)
                    let addr = readUInt64(data, at: secCursor + 32)
                    let size = readUInt64(data, at: secCursor + 40)
                    let offset = readUInt32(data, at: secCursor + 48)
                    let flags = readUInt32(data, at: secCursor + 64)
                    sections.append(MachOSection(
                        segmentName: segOfSect,
                        sectionName: sectName,
                        address: addr,
                        size: size,
                        fileOffset: offset,
                        flags: flags
                    ))
                    secCursor += 80
                }

            case LC_SYMTAB:
                guard cmdsize >= 24 else { break }
                let symoff = Int(readUInt32(data, at: cursor + 8))
                let nsyms = Int(readUInt32(data, at: cursor + 12))
                let stroff = Int(readUInt32(data, at: cursor + 16))
                let strsize = Int(readUInt32(data, at: cursor + 20))
                guard stroff + strsize <= data.count else { break }
                for i in 0..<nsyms {
                    let entryOff = symoff + i * 16
                    guard entryOff + 16 <= data.count else { break }
                    let strx = Int(readUInt32(data, at: entryOff))
                    let nType = data[entryOff + 4]
                    let nSect = data[entryOff + 5]
                    let nValue = readUInt64(data, at: entryOff + 8)
                    // Skip STAB debug entries
                    if (nType & UInt8(N_STAB)) != 0 { continue }
                    let typeBits = nType & UInt8(N_TYPE)
                    guard typeBits == UInt8(N_SECT) else { continue }
                    guard strx < strsize else { continue }
                    let name = readNullTerminatedString(data, at: stroff + strx, limit: stroff + strsize)
                    guard !name.isEmpty else { continue }
                    symbols.append(MachOSymbol(
                        name: name,
                        address: nValue,
                        sectionIndex: nSect,
                        type: nType,
                        isExternal: (nType & UInt8(N_EXT)) != 0
                    ))
                }

            case LC_UUID:
                guard cmdsize >= 24 else { break }
                let bytes = [UInt8](data[(cursor + 8)..<(cursor + 24)])
                uuid = String(
                    format: "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
                    bytes[0], bytes[1], bytes[2], bytes[3],
                    bytes[4], bytes[5],
                    bytes[6], bytes[7],
                    bytes[8], bytes[9],
                    bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
                )

            case LC_FUNCTION_STARTS:
                guard cmdsize >= 16 else { break }
                funcStartsOffset = Int(readUInt32(data, at: cursor + 8))
                funcStartsSize = Int(readUInt32(data, at: cursor + 12))

            default:
                break
            }

            cursor += cmdsize
        }

        var functionStarts: [UInt64] = []
        if let fOff = funcStartsOffset, let fSize = funcStartsSize, fOff + fSize <= data.count {
            var pos = fOff
            let end = fOff + fSize
            var currentAddr = textSegmentVMAddr
            while pos < end {
                let (delta, nextPos) = decodeULEB128(data, from: pos, limit: end)
                pos = nextPos
                if delta == 0 { break }
                currentAddr += delta
                functionStarts.append(currentAddr)
            }
        }

        return MachOBinary(
            path: path,
            isUniversal: isUniversal,
            sliceOffset: sliceOffset,
            sliceSize: sliceSize,
            fileType: fileType,
            architecture: "arm64",
            uuid: uuid,
            sha256: sha256,
            textSegmentVMAddr: textSegmentVMAddr,
            sections: sections,
            symbols: symbols,
            functionStarts: functionStarts,
            sliceData: data
        )
    }

    private func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset]) |
        (UInt32(data[offset + 1]) << 8) |
        (UInt32(data[offset + 2]) << 16) |
        (UInt32(data[offset + 3]) << 24)
    }

    private func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24) |
        (UInt32(data[offset + 1]) << 16) |
        (UInt32(data[offset + 2]) << 8) |
        UInt32(data[offset + 3])
    }

    private func readUInt64(_ data: Data, at offset: Int) -> UInt64 {
        let lo = UInt64(readUInt32(data, at: offset))
        let hi = UInt64(readUInt32(data, at: offset + 4))
        return lo | (hi << 32)
    }

    private func readUInt64BE(_ data: Data, at offset: Int) -> UInt64 {
        let hi = UInt64(readUInt32BE(data, at: offset))
        let lo = UInt64(readUInt32BE(data, at: offset + 4))
        return (hi << 32) | lo
    }

    private func readFixedString(_ data: Data, at offset: Int, maxLen: Int) -> String {
        var bytes: [UInt8] = []
        for i in 0..<maxLen {
            let b = data[offset + i]
            if b == 0 { break }
            bytes.append(b)
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private func readNullTerminatedString(_ data: Data, at offset: Int, limit: Int) -> String {
        var end = offset
        while end < limit && data[end] != 0 {
            end += 1
        }
        return String(decoding: data[offset..<end], as: UTF8.self)
    }

    private func decodeULEB128(_ data: Data, from start: Int, limit: Int) -> (UInt64, Int) {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var pos = start
        while pos < limit {
            let byte = data[pos]
            pos += 1
            result |= UInt64(byte & 0x7f) << shift
            if (byte & 0x80) == 0 { break }
            shift += 7
            if shift >= 64 { break }
        }
        return (result, pos)
    }
}
