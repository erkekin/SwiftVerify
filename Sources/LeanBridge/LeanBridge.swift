import Foundation
import CryptoKit
import MachOReader
import ARM64Extractor

public enum VerificationStatus: String, Codable, Sendable {
    case verified = "VERIFIED"
    case refuted = "REFUTED"
    case unsupported = "UNSUPPORTED"
    case inconclusive = "INCONCLUSIVE"
    case error = "ERROR"
}

public enum SpecKind: String, Codable, Sendable {
    case unaryUInt64
    case binaryUInt64
    case unaryBool
}

public struct SpecMetadata: Sendable {
    public let path: String
    public let sha256: String
    public let moduleName: String?
    public let defName: String
    public let kind: SpecKind
    public let propertyDescription: String
    public let rawSource: String
}

public struct StepChecks: Codable, Sendable {
    public let machineCodeExtracted: Bool
    public let instructionDecoding: Bool
    public let symbolicExecution: Bool
    public let leanProofChecking: Bool
}

public struct VerificationReport: Codable, Sendable {
    public let status: VerificationStatus
    public let binaryPath: String
    public let binarySHA256: String
    public let format: String
    public let architecture: String
    public let function: String
    public let mangledSymbol: String
    public let demangledSymbol: String
    public let functionAddress: String
    public let instructionCount: Int
    public let inputWidthBits: Int
    public let extractedBytes: [String]
    public let instructions: [ExtractedInstruction]
    public let specificationPath: String
    public let specificationHash: String
    public let propertyDescription: String
    public let proofFile: String?
    public let axiomsUsed: [String]
    public let counterexample: String?
    public let failureReason: String?
    public let checks: StepChecks
    public let compilerVersion: String
    public let leanVersion: String
    public let arm64ModelVersion: String
    public let durationMs: Int
    public let trustedAssumptions: [String]
}

public struct LeanVerifier: Sendable {
    public let leanProjectDir: String
    public static let modelVersion = "swiftverify-arm64-v0.1"

    public init(leanProjectDir: String? = nil) {
        if let dir = leanProjectDir {
            self.leanProjectDir = dir
        } else {
            let cwd = FileManager.default.currentDirectoryPath
            let candidate = URL(fileURLWithPath: cwd).appendingPathComponent("Lean").path
            self.leanProjectDir = candidate
        }
    }

    public func verify(
        binary: MachOBinary,
        displayBinaryPath: String,
        extracted: ExtractedFunction,
        specPath: String
    ) -> VerificationReport {
        let startTime = Date()
        let compilerVer = Self.queryCommand("/usr/bin/swiftc", args: ["--version"]).components(separatedBy: "\n").first ?? "unknown"
        let leanVer = Self.queryLeanVersion(leanDir: leanProjectDir)
        let assumptions = [
            "ARM64 ISA semantics in Lean/SwiftVerify/{CPU,Decode,Execute}.lean accurately model AArch64 hardware.",
            "Swift/ARM64 calling convention: arguments in X0 (and X1), return value in X0/W0, return via RET X30.",
            "Mach-O parser extracts the exact unmodified machine-code bytes for the target symbol.",
            "Lean 4 kernel soundness and standard axioms (propext, Classical.choice, Quot.sound)."
        ]

        guard let spec = try? parseSpec(path: specPath) else {
            return makeReport(
                status: .error, binary: binary, displayBinaryPath: displayBinaryPath,
                extracted: extracted, specPath: specPath, specHash: "",
                propertyDescription: "Unable to parse specification",
                proofFile: nil, axioms: [], counterexample: nil,
                failureReason: "Could not read or parse specification file at \(specPath)",
                checks: StepChecks(machineCodeExtracted: true, instructionDecoding: false, symbolicExecution: false, leanProofChecking: false),
                compilerVer: compilerVer, leanVer: leanVer, startTime: startTime, assumptions: assumptions
            )
        }

        // Step 1: Decode every extracted 32-bit word using Lean's actual `SwiftVerify.decode`.
        let decodeCheck = runDecodeCheck(words: extracted.words)
        switch decodeCheck {
        case .unsupported(let idx, let word, let reason):
            let addr = extracted.addressValue + UInt64(idx * 4)
            return makeReport(
                status: .unsupported, binary: binary, displayBinaryPath: displayBinaryPath,
                extracted: extracted, specPath: specPath, specHash: spec.sha256,
                propertyDescription: spec.propertyDescription,
                proofFile: nil, axioms: [], counterexample: nil,
                failureReason: String(format: "Unsupported ARM64 instruction at 0x%llx (0x%08x): %@", addr, word, reason),
                checks: StepChecks(machineCodeExtracted: true, instructionDecoding: false, symbolicExecution: false, leanProofChecking: false),
                compilerVer: compilerVer, leanVer: leanVer, startTime: startTime, assumptions: assumptions
            )
        case .error(let msg):
            return makeReport(
                status: .error, binary: binary, displayBinaryPath: displayBinaryPath,
                extracted: extracted, specPath: specPath, specHash: spec.sha256,
                propertyDescription: spec.propertyDescription,
                proofFile: nil, axioms: [], counterexample: nil,
                failureReason: msg,
                checks: StepChecks(machineCodeExtracted: true, instructionDecoding: false, symbolicExecution: false, leanProofChecking: false),
                compilerVer: compilerVer, leanVer: leanVer, startTime: startTime, assumptions: assumptions
            )
        case .ok(let decodedInsts):
            // Step 2: Generate Lean proof module with exact extracted machine code and check with Lean kernel.
            let proofPath = generateProofFile(extracted: extracted, spec: spec, decodedInsts: decodedInsts)
            let proofResult = runLeanFile(path: proofPath)

            if proofResult.exitCode == 0 {
                let axioms = parseAxioms(from: proofResult.stdout + "\n" + proofResult.stderr)
                let forbidden = axioms.filter { $0.contains("sorryAx") || (!["propext", "Classical.choice", "Quot.sound", "Lean.ofReduceBool", "Lean.trustCompiler"].contains($0)) }
                if forbidden.isEmpty && !axioms.isEmpty {
                    return makeReport(
                        status: .verified, binary: binary, displayBinaryPath: displayBinaryPath,
                        extracted: extracted, specPath: specPath, specHash: spec.sha256,
                        propertyDescription: spec.propertyDescription,
                        proofFile: proofPath, axioms: axioms, counterexample: nil, failureReason: nil,
                        checks: StepChecks(machineCodeExtracted: true, instructionDecoding: true, symbolicExecution: true, leanProofChecking: true),
                        compilerVer: compilerVer, leanVer: leanVer, startTime: startTime, assumptions: assumptions
                    )
                }
            }

            // Step 3: Proof did not succeed. Distinguish REFUTED (with Lean-checked counterexample) vs INCONCLUSIVE.
            if let refutation = attemptRefutation(extracted: extracted, spec: spec, decodedInsts: decodedInsts) {
                return makeReport(
                    status: .refuted, binary: binary, displayBinaryPath: displayBinaryPath,
                    extracted: extracted, specPath: specPath, specHash: spec.sha256,
                    propertyDescription: spec.propertyDescription,
                    proofFile: refutation.proofPath, axioms: refutation.axioms,
                    counterexample: refutation.description,
                    failureReason: "Compiled machine code violates specification on concrete input: \(refutation.description)",
                    checks: StepChecks(machineCodeExtracted: true, instructionDecoding: true, symbolicExecution: true, leanProofChecking: false),
                    compilerVer: compilerVer, leanVer: leanVer, startTime: startTime, assumptions: assumptions
                )
            }

            return makeReport(
                status: .inconclusive, binary: binary, displayBinaryPath: displayBinaryPath,
                extracted: extracted, specPath: specPath, specHash: spec.sha256,
                propertyDescription: spec.propertyDescription,
                proofFile: proofPath, axioms: [], counterexample: nil,
                failureReason: "Lean could not discharge the proof and no concrete counterexample was found.",
                checks: StepChecks(machineCodeExtracted: true, instructionDecoding: true, symbolicExecution: false, leanProofChecking: false),
                compilerVer: compilerVer, leanVer: leanVer, startTime: startTime, assumptions: assumptions
            )
        }
    }

    // MARK: - Spec Parsing

    public func parseSpec(path: String) throws -> SpecMetadata {
        let url = URL(fileURLWithPath: path)
        let data = try Data(contentsOf: url)
        let sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let src = String(decoding: data, as: UTF8.self)

        // Parse `def <name> ...`
        var defName = ""
        var kind: SpecKind = .unaryUInt64
        for line in src.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("def ") {
                let rest = trimmed.dropFirst(4)
                if let nameEnd = rest.firstIndex(where: { $0 == " " || $0 == "(" || $0 == ":" }) {
                    defName = String(rest[..<nameEnd])
                }
                if trimmed.contains("(x y : BitVec 64)") || (trimmed.contains("(x : BitVec 64)") && trimmed.contains("(y : BitVec 64)")) {
                    kind = .binaryUInt64
                } else if trimmed.contains(": Bool") {
                    kind = .unaryBool
                } else {
                    kind = .unaryUInt64
                }
                break
            }
        }

        // Extract human-readable property description from comment header
        var propLines: [String] = []
        var inComment = false
        for line in src.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("/-") { inComment = true; continue }
            if t.hasPrefix("-/") { break }
            if inComment && !t.isEmpty && !t.hasPrefix("Independent Formal Specification") {
                propLines.append(t.replacingOccurrences(of: "Intended requirement: ", with: ""))
            }
        }
        let propDesc = propLines.isEmpty ? "Satisfies \(defName)" : propLines.joined(separator: " ")

        // Determine if this spec lives in Lean/Specifications/<Name>.lean
        var moduleName: String? = nil
        let resolvedSpecPath = url.standardizedFileURL.path
        let specsDir = URL(fileURLWithPath: leanProjectDir).appendingPathComponent("Specifications").standardizedFileURL.path
        if resolvedSpecPath.hasPrefix(specsDir + "/") && resolvedSpecPath.hasSuffix(".lean") {
            let base = url.deletingPathExtension().lastPathComponent
            moduleName = "Specifications.\(base)"
        }

        return SpecMetadata(
            path: path,
            sha256: sha256,
            moduleName: moduleName,
            defName: defName,
            kind: kind,
            propertyDescription: propDesc,
            rawSource: src
        )
    }

    // MARK: - Step 1: Lean Decode Check

    private enum DecodeCheckOutcome {
        case ok([String]) // Lean AST expressions for each instruction
        case unsupported(index: Int, word: UInt32, reason: String)
        case error(String)
    }

    private func runDecodeCheck(words: [UInt32]) -> DecodeCheckOutcome {
        var lines: [String] = [
            "import SwiftVerify.Decode",
            "open SwiftVerify",
            "private def emitInst (idx : Nat) (w : BitVec 32) : IO Unit :=",
            "  match decode w with",
            "  | .ok inst => IO.println s!\"OK:{idx}:{repr inst}\"",
            "  | .unsupported _ reason => IO.println s!\"UNSUPPORTED:{idx}:{reason}\"",
            "#eval show IO Unit from do"
        ]
        for (i, w) in words.enumerated() {
            lines.append(String(format: "  emitInst %d 0x%08x#32", i, w))
        }

        let tmpPath = URL(fileURLWithPath: leanProjectDir)
            .appendingPathComponent("Generated/.decode_check_\(UUID().uuidString.prefix(8)).lean").path
        do {
            try lines.joined(separator: "\n").write(toFile: tmpPath, atomically: true, encoding: .utf8)
        } catch {
            return .error("Failed writing decode check file: \(error)")
        }
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }

        let res = runLeanFile(path: tmpPath)
        guard res.exitCode == 0 else {
            return .error("Lean decode check failed: \(res.stderr)\(res.stdout)")
        }

        var decoded: [String] = []
        for line in res.stdout.split(separator: "\n") {
            let s = String(line)
            if s.hasPrefix("UNSUPPORTED:") {
                let parts = s.split(separator: ":", maxSplits: 2)
                let idx = Int(parts[1]) ?? 0
                let reason = parts.count > 2 ? String(parts[2]) : "Unmodeled instruction"
                let word = idx < words.count ? words[idx] : 0
                return .unsupported(index: idx, word: word, reason: reason)
            } else if s.hasPrefix("OK:") {
                let parts = s.split(separator: ":", maxSplits: 2)
                if parts.count == 3 {
                    decoded.append(String(parts[2]))
                }
            }
        }
        guard decoded.count == words.count else {
            return .error("Decode count mismatch: expected \(words.count), got \(decoded.count)")
        }
        return .ok(decoded)
    }

    // MARK: - Step 2: Dynamic Lean Proof Generation

    private func generateProofFile(extracted: ExtractedFunction, spec: SpecMetadata, decodedInsts: [String]) -> String {
        let sanitized = extracted.function.filter { $0.isLetter || $0.isNumber || $0 == "_" }
        let shortHash = String(extracted.bytes.joined().prefix(8))
        let fileName = "Verify_\(sanitized)_\(shortHash).lean"
        let outPath = URL(fileURLWithPath: leanProjectDir)
            .appendingPathComponent("Generated/\(fileName)").path

        let wordsLean = extracted.words.map { String(format: "0x%08x#32", $0) }.joined(separator: ", ")
        let fuel = extracted.words.count + 2
        let specImport = spec.moduleName.map { "import \($0)" } ?? ""
        let embeddedSpec = spec.moduleName == nil ? spec.rawSource : ""
        let specRef = spec.moduleName != nil ? "Specifications.\(spec.defName)" : spec.defName

        var hdLines: [String] = []
        var stepLines: [String] = []
        for (i, w) in extracted.words.enumerated() {
            let instExpr = normalizeReprToLean(decodedInsts[i])
            hdLines.append(String(format: "  have hd%d : decode 0x%08x#32 = .ok (%@) := rfl", i, w, instExpr))
            stepLines.append("  rw [executeProgram_step (by rfl) (by simp [extractedCode]) hd\(i)]")
        }

        let theoremDecl: String
        let proofTail: String
        switch spec.kind {
        case .unaryUInt64:
            theoremDecl = "theorem verify_\(sanitized) : SatisfiesUnaryUInt64 extractedCode \(fuel) \(specRef) := by\n  intro s0 x"
            proofTail = """
              refine ⟨_, rfl, ?_⟩
              simp [\(specRef)]
              first
              | rfl
              | (apply BitVec.eq_of_toNat_eq; simp [BitVec.toNat_add, BitVec.toNat_sub, BitVec.toNat_mul, BitVec.toNat_shiftLeft, BitVec.toNat_and, Nat.shiftLeft_eq]; try rw [show x.toNat &&& 9223372036854775807 = x.toNat % 2 ^ 63 from by simpa using Nat.and_two_pow_sub_one_eq_mod x.toNat 63]; have hx := x.isLt; omega)
            """
        case .binaryUInt64:
            theoremDecl = "theorem verify_\(sanitized) : SatisfiesBinaryUInt64 extractedCode \(fuel) \(specRef) := by\n  intro s0 x y"
            proofTail = """
              refine ⟨_, rfl, ?_⟩
              simp [\(specRef)]
              first
              | rfl
              | (apply BitVec.eq_of_toNat_eq; simp [BitVec.toNat_add, BitVec.toNat_sub, BitVec.toNat_mul]; omega)
              | (have hx := x.isLt; have hy := y.isLt; by_cases hgt : y.toNat < x.toNat
                 · simp [hgt]; intro h1 _; omega
                 · by_cases heq : y.toNat = x.toNat
                   · have hxeq : x = y := BitVec.eq_of_toNat_eq heq.symm; subst hxeq; simp
                   · simp [hgt]; intro h; have h0 := h (by omega); have h0' := congrArg BitVec.toNat h0; simp at h0'; omega)
            """
        case .unaryBool:
            theoremDecl = "theorem verify_\(sanitized) : SatisfiesUnaryBool extractedCode \(fuel) \(specRef) := by\n  intro s0 x"
            proofTail = """
              refine ⟨_, rfl, ?_⟩
              simp [\(specRef)]
              have hmod : (x &&& 1#64) = 0#64 ↔ x.toNat % 2 = 0 := by
                constructor
                · intro h
                  have h' := congrArg BitVec.toNat h
                  simp [BitVec.toNat_and] at h'
                  have ha : x.toNat &&& 1 = x.toNat % 2 := by simpa using Nat.and_two_pow_sub_one_eq_mod x.toNat 1
                  omega
                · intro h
                  apply BitVec.eq_of_toNat_eq
                  simp [BitVec.toNat_and]
                  have ha : x.toNat &&& 1 = x.toNat % 2 := by simpa using Nat.and_two_pow_sub_one_eq_mod x.toNat 1
                  omega
              by_cases heven : x.toNat % 2 = 0
              · have hz : (x &&& 1#64) = 0#64 := hmod.mpr heven
                simp [heven, hz]
              · have hnz : (x &&& 1#64) ≠ 0#64 := fun h => heven (hmod.mp h)
                simp [heven, hnz]
            """
        }

        let source = """
        /-
          Auto-generated by SwiftVerify for \(extracted.demangledSymbol)
          Address: \(extracted.address)
        -/
        import SwiftVerify
        \(specImport)

        \(embeddedSpec)

        namespace GeneratedVerify_\(sanitized)_\(shortHash)

        open SwiftVerify

        def extractedCode : MachineCode :=
          { baseAddr := \(extracted.address)#64
            words := [\(wordsLean)] }

        \(theoremDecl)
        \(hdLines.joined(separator: "\n"))
        \(stepLines.joined(separator: "\n"))
          rw [executeProgram_done (by rfl)]
        \(proofTail)

        #print axioms verify_\(sanitized)

        end GeneratedVerify_\(sanitized)_\(shortHash)
        """

        try? source.write(toFile: outPath, atomically: true, encoding: .utf8)
        return outPath
    }

    // MARK: - Step 3: Concrete Counterexample Refutation

    private struct RefutationResult {
        let proofPath: String
        let axioms: [String]
        let description: String
    }

    private func attemptRefutation(extracted: ExtractedFunction, spec: SpecMetadata, decodedInsts: [String]) -> RefutationResult? {
        let wordsLean = extracted.words.map { String(format: "0x%08x#32", $0) }.joined(separator: ", ")
        let fuel = extracted.words.count + 2
        let specImport = spec.moduleName.map { "import \($0)" } ?? ""
        let embeddedSpec = spec.moduleName == nil ? spec.rawSource : ""
        let specRef = spec.moduleName != nil ? "Specifications.\(spec.defName)" : spec.defName

        // Search small boundary inputs via Lean `#eval`
        let searchScript: String
        switch spec.kind {
        case .unaryUInt64:
            searchScript = """
            import SwiftVerify
            \(specImport)
            \(embeddedSpec)
            open SwiftVerify
            def code : MachineCode := { baseAddr := \(extracted.address)#64, words := [\(wordsLean)] }
            def s0 : CPUState := ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩
            def inputs : List (BitVec 64) := [0#64, 1#64, 2#64, 3#64, 7#64, 42#64, 0x7fffffffffffffff#64, 0xffffffffffffffff#64]
            #eval show IO Unit from do
              for x in inputs do
                match executeProgram code \(fuel) (initState1 s0 code.baseAddr x) with
                | .returned sf =>
                  let actual := returnUInt64 sf
                  let expected := \(specRef) x
                  if actual != expected then
                    IO.println s!"COUNTEREXAMPLE:{x.toNat}:{actual.toNat}:{expected.toNat}"
                    return
                | _ => pure ()
            """
        case .binaryUInt64:
            searchScript = """
            import SwiftVerify
            \(specImport)
            \(embeddedSpec)
            open SwiftVerify
            def code : MachineCode := { baseAddr := \(extracted.address)#64, words := [\(wordsLean)] }
            def s0 : CPUState := ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩
            def inputs : List (BitVec 64 × BitVec 64) := [(0#64,0#64), (1#64,0#64), (0#64,1#64), (1#64,2#64), (5#64,3#64), (0xffffffffffffffff#64, 1#64)]
            #eval show IO Unit from do
              for (x, y) in inputs do
                match executeProgram code \(fuel) (initState2 s0 code.baseAddr x y) with
                | .returned sf =>
                  let actual := returnUInt64 sf
                  let expected := \(specRef) x y
                  if actual != expected then
                    IO.println s!"COUNTEREXAMPLE:{x.toNat},{y.toNat}:{actual.toNat}:{expected.toNat}"
                    return
                | _ => pure ()
            """
        case .unaryBool:
            searchScript = """
            import SwiftVerify
            \(specImport)
            \(embeddedSpec)
            open SwiftVerify
            def code : MachineCode := { baseAddr := \(extracted.address)#64, words := [\(wordsLean)] }
            def s0 : CPUState := ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩
            def inputs : List (BitVec 64) := [0#64, 1#64, 2#64, 3#64, 0xffffffffffffffff#64]
            #eval show IO Unit from do
              for x in inputs do
                match executeProgram code \(fuel) (initState1 s0 code.baseAddr x) with
                | .returned sf =>
                  let actual := returnBool sf
                  let expected := \(specRef) x
                  if actual != expected then
                    IO.println s!"COUNTEREXAMPLE:{x.toNat}:{actual}:{expected}"
                    return
                | _ => pure ()
            """
        }

        let tmpSearch = URL(fileURLWithPath: leanProjectDir)
            .appendingPathComponent("Generated/.refute_search_\(UUID().uuidString.prefix(8)).lean").path
        try? searchScript.write(toFile: tmpSearch, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tmpSearch) }

        let searchRes = runLeanFile(path: tmpSearch)
        guard searchRes.exitCode == 0,
              let ceLine = searchRes.stdout.split(separator: "\n").first(where: { $0.hasPrefix("COUNTEREXAMPLE:") }) else {
            return nil
        }

        let parts = ceLine.split(separator: ":")
        guard parts.count == 4 else { return nil }
        let inputStr = String(parts[1])
        let actualStr = String(parts[2])
        let expectedStr = String(parts[3])

        // Now formally PROVE the counterexample in Lean!
        let sanitized = extracted.function.filter { $0.isLetter || $0.isNumber || $0 == "_" }
        let shortHash = String(extracted.bytes.joined().prefix(8))
        let refutePath = URL(fileURLWithPath: leanProjectDir)
            .appendingPathComponent("Generated/Refute_\(sanitized)_\(shortHash).lean").path

        var hdLines: [String] = []
        var stepLines: [String] = []
        for (i, w) in extracted.words.enumerated() {
            let instExpr = normalizeReprToLean(decodedInsts[i])
            hdLines.append(String(format: "  have hd%d : decode 0x%08x#32 = .ok (%@) := rfl", i, w, instExpr))
            stepLines.append("  rw [executeProgram_step (by rfl) (by simp [extractedCode, Fin.val_ofNat]) hd\(i)]")
        }

        let refuteTheorem: String
        switch spec.kind {
        case .unaryUInt64:
            refuteTheorem = """
            theorem refute_\(sanitized) : RefutesUnaryUInt64 extractedCode \(fuel) \(specRef) \(inputStr)#64 := by
              intro s0
            \(hdLines.joined(separator: "\n"))
            \(stepLines.joined(separator: "\n"))
              rw [executeProgram_done (by rfl)]
              refine ⟨_, rfl, ?_⟩
              simp [\(specRef), Fin.val_ofNat]
            """
        case .binaryUInt64:
            let xy = inputStr.split(separator: ",")
            let xVal = xy.first.map(String.init) ?? "0"
            let yVal = xy.count > 1 ? String(xy[1]) : "0"
            refuteTheorem = """
            theorem refute_\(sanitized) : ¬ SatisfiesBinaryUInt64 extractedCode \(fuel) \(specRef) := by
              intro hSat
              obtain ⟨sf, hExec, hVal⟩ := hSat ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩ \(xVal)#64 \(yVal)#64
              have hStep : executeProgram extractedCode \(fuel) (initState2 ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩ extractedCode.baseAddr \(xVal)#64 \(yVal)#64) = _ := by
            \(hdLines.joined(separator: "\n"))
            \(stepLines.joined(separator: "\n"))
                rw [executeProgram_done (by rfl)]
              rw [hStep] at hExec
              injection hExec with hEq
              subst hEq
              simp [\(specRef)] at hVal
            """
        case .unaryBool:
            refuteTheorem = """
            theorem refute_\(sanitized) : ¬ SatisfiesUnaryBool extractedCode \(fuel) \(specRef) := by
              intro hSat
              obtain ⟨sf, hExec, hVal, _⟩ := hSat ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩ \(inputStr)#64
              have hStep : executeProgram extractedCode \(fuel) (initState1 ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩ extractedCode.baseAddr \(inputStr)#64) = _ := by
            \(hdLines.joined(separator: "\n"))
            \(stepLines.joined(separator: "\n"))
                rw [executeProgram_done (by rfl)]
              rw [hStep] at hExec
              injection hExec with hEq
              subst hEq
              simp [\(specRef)] at hVal
            """
        }

        let refuteSrc = """
        import SwiftVerify
        \(specImport)
        \(embeddedSpec)

        namespace GeneratedRefute_\(sanitized)_\(shortHash)
        open SwiftVerify

        def extractedCode : MachineCode :=
          { baseAddr := \(extracted.address)#64
            words := [\(wordsLean)] }

        \(refuteTheorem)

        #print axioms refute_\(sanitized)

        end GeneratedRefute_\(sanitized)_\(shortHash)
        """

        try? refuteSrc.write(toFile: refutePath, atomically: true, encoding: .utf8)
        let res = runLeanFile(path: refutePath)
        guard res.exitCode == 0 else { return nil }
        let axioms = parseAxioms(from: res.stdout + "\n" + res.stderr)
        guard !axioms.contains(where: { $0.contains("sorryAx") }) else { return nil }

        let desc = "input=\(inputStr), actual=\(actualStr), expected=\(expectedStr)"
        return RefutationResult(proofPath: refutePath, axioms: axioms, description: desc)
    }

    // MARK: - Helpers

    private func normalizeReprToLean(_ repr: String) -> String {
        // Lean's `repr` outputs `SwiftVerify.Instruction.ubfm true 0 0 63 62` and `8#4` / `1#64`
        // Fin 32 literals work directly as numeric literals in Lean (`0`, `30`, `31`),
        // and `BitVec` literals like `0x0000000000000001#64` parse cleanly.
        repr
    }

    private func runLeanFile(path: String) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.currentDirectoryURL = URL(fileURLWithPath: leanProjectDir)
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = ["lake", "env", "lean", path]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (
                proc.terminationStatus,
                String(decoding: outData, as: UTF8.self),
                String(decoding: errData, as: UTF8.self)
            )
        } catch {
            return (1, "", "\(error)")
        }
    }

    private func parseAxioms(from output: String) -> [String] {
        // Format: `'TheoremName' depends on axioms: [propext, Classical.choice, Quot.sound]`
        for line in output.split(separator: "\n") {
            let s = String(line)
            if let range = s.range(of: "depends on axioms: [") {
                let rest = s[range.upperBound...]
                if let endIdx = rest.firstIndex(of: "]") {
                    return rest[..<endIdx]
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                }
            }
            if s.contains("does not depend on any axioms") {
                return ["(none)"]
            }
        }
        return []
    }

    private static func queryCommand(_ path: String, args: [String]) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return "unknown"
        }
    }

    private static func queryLeanVersion(leanDir: String) -> String {
        let proc = Process()
        proc.currentDirectoryURL = URL(fileURLWithPath: leanDir)
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = ["lake", "env", "lean", "--version"]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return String(decoding: data, as: UTF8.self).components(separatedBy: "\n").first ?? "unknown"
        } catch {
            return "unknown"
        }
    }

    private func makeReport(
        status: VerificationStatus,
        binary: MachOBinary,
        displayBinaryPath: String,
        extracted: ExtractedFunction,
        specPath: String,
        specHash: String,
        propertyDescription: String,
        proofFile: String?,
        axioms: [String],
        counterexample: String?,
        failureReason: String?,
        checks: StepChecks,
        compilerVer: String,
        leanVer: String,
        startTime: Date,
        assumptions: [String]
    ) -> VerificationReport {
        let durationMs = Int(Date().timeIntervalSince(startTime) * 1000)
        return VerificationReport(
            status: status,
            binaryPath: displayBinaryPath,
            binarySHA256: binary.sha256,
            format: "Mach-O",
            architecture: "ARM64",
            function: extracted.function,
            mangledSymbol: extracted.mangledSymbol,
            demangledSymbol: extracted.demangledSymbol,
            functionAddress: extracted.address,
            instructionCount: extracted.words.count,
            inputWidthBits: 64,
            extractedBytes: extracted.bytes,
            instructions: extracted.instructions,
            specificationPath: specPath,
            specificationHash: specHash,
            propertyDescription: propertyDescription,
            proofFile: proofFile,
            axiomsUsed: axioms,
            counterexample: counterexample,
            failureReason: failureReason,
            checks: checks,
            compilerVersion: compilerVer,
            leanVersion: leanVer,
            arm64ModelVersion: Self.modelVersion,
            durationMs: durationMs,
            trustedAssumptions: assumptions
        )
    }
}
