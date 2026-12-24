# SwiftVerify Architecture

SwiftVerify formally verifies compiled Swift ARM64 machine code directly from Mach-O binaries and unsigned iOS development `.ipa` bundles using Lean 4.

## Pipeline Overview

```mermaid
flowchart LR
    A["Swift Source (.swift)"] -->|"swiftc -O (ARM64)"| B["Mach-O Binary / .ipa + .dSYM"]
    B -->|"MachOReader (LC_SEGMENT_64, LC_SYMTAB, LC_UUID, LC_FUNCTION_STARTS)"| C["ARM64Extractor"]
    C -->|"Raw 32-bit Words + Base VA"| D["LeanBridge"]
    E["Independent Specification (Lean/Specifications/*.lean)"] --> D
    D -->|"1. Decode Check (SwiftVerify.decode)"| F{"All Instructions Modeled?"}
    F -->|"No"| G["UNSUPPORTED"]
    F -->|"Yes"| H["Generated Lean Proof Module"]
    H -->|"2. Symbolic Execution & Kernel Check (lake env lean)"| I{"Lean Kernel + Axiom Audit"}
    I -->|"PASS (0 sorry, std axioms)"| J["VERIFIED + JSON Report"]
    I -->|"FAIL"| K["3. Counterexample Search + Lean Refutation Proof"]
    K -->|"Refutation Proved"| L["REFUTED (Concrete Counterexample)"]
    K -->|"No Counterexample"| M["INCONCLUSIVE"]
```

## Module Breakdown

### 1. `MachOReader` (`Sources/MachOReader/`)
- Native Swift binary parser for 64-bit Mach-O (`MH_MAGIC_64`) and Universal/Fat (`FAT_MAGIC`, `FAT_CIGAM`, `FAT_MAGIC_64`, `FAT_CIGAM_64`) files.
- Parses `LC_SEGMENT_64` / `section_64` to locate executable sections (`__TEXT,__text`), `LC_SYMTAB` for symbol entries, `LC_FUNCTION_STARTS` (ULEB128 deltas) for exact function boundaries, and `LC_UUID` to verify companion `.dSYM` bundles match the binary.
- `IPALoader` unpacks `.ipa` archives, discovers `Payload/*.app`, parses `Info.plist` for `CFBundleExecutable`, and feeds the extracted ARM64 Mach-O binary into `MachOParser`.

### 2. `ARM64Extractor` (`Sources/ARM64Extractor/`)
- Demangles Swift symbols via `swift demangle --compact`.
- Resolves functions by short name, qualified name, or exact mangled symbol, failing explicitly on missing or ambiguous matches.
- Extracts exact 32-bit little-endian ARM64 instruction words and raw bytes from `__TEXT,__text`, preserving virtual addresses.
- Invokes `xcrun llvm-objdump` strictly for human-readable disassembly; **the raw 32-bit instruction words are the sole authoritative input to Lean**.

### 3. Lean 4 Formal Model (`Lean/SwiftVerify/`)
- **`CPU.lean`**: Models `X0..X30`, 32-bit zero-extending aliases `W0..W30`, `XZR`/`WZR` (index 31), `SP`, `PC`, `NZCV` flags, and `returned : Bool`.
- **`Decode.lean`**: Decodes raw `BitVec 32` words into an inductive `Instruction` AST (`ADD`/`ADDS`/`SUB`/`SUBS` immediate and shifted register, `UBFM` including `LSL`/`LSR`, logical immediate with full ARMv8-A `DecodeBitMasks`, logical shifted register, `CSEL`/`CSINC`/`CSINV`/`CSNEG` including `CSET`, `MOVZ`, and `RET`). Any unmodeled or reserved bit pattern returns `DecodeResult.unsupported`.
- **`Execute.lean`**: Small-step operational semantics (`execInstruction`, `executeProgram`) plus symbolic step lemmas (`executeProgram_step`, `executeProgram_done`).
- **`CallingConvention.lean`**: Builds initial states from an **arbitrary** caller `s0 : CPUState`, constraining only `X0` (and `X1`), `pc := baseAddr`, and `returned := false`.
- **`Correctness.lean`**: Universally quantified correctness predicates (`SatisfiesUnaryUInt64`, `SatisfiesBinaryUInt64`, `SatisfiesUnaryBool`) and formal refutation predicates (`RefutesUnaryUInt64`).

### 4. `LeanBridge` (`Sources/LeanBridge/`)
- Orchestrates the 3-stage verification pipeline:
  1. **Decode check**: runs `SwiftVerify.decode` on every extracted word in Lean.
  2. **Proof generation & checking**: emits a Lean module embedding the exact extracted `MachineCode`, imports the independent specification, checks it via `lake env lean`, and audits `#print axioms`.
  3. **Counterexample refutation**: if verification fails, searches boundary inputs via Lean `#eval` and, when a counterexample is found, generates and Lean-checks a formal refutation proof before reporting `REFUTED`.
