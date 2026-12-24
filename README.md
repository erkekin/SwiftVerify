# SwiftVerify

**Formal Verification of Compiled Swift ARM64 Machine Code in Lean 4**

SwiftVerify is a proof-of-concept command-line tool and Lean 4 formal verification pipeline that proves the functional correctness of compiled Swift functions **directly against their ARM64 machine-code bytes** inside macOS Mach-O binaries and iOS `.ipa` bundles — inspired by Google DeepMind's [AlphaProof Code / `arm64-semantics`](https://github.com/google-deepmind/code-verification) and [`LNSym`](https://github.com/leanprover/LNSym).

## Architecture

```mermaid
flowchart LR
    A["Swift Source (.swift)"] -->|"swiftc -O (ARM64)"| B["Mach-O Binary / .ipa + .dSYM"]
    B -->|"MachOReader"| C["ARM64Extractor"]
    C -->|"Raw 32-bit ARM64 Words"| D["LeanBridge"]
    E["Independent Lean Spec"] --> D
    D -->|"Decode Check"| F{"All Modeled?"}
    F -->|"No"| G["UNSUPPORTED"]
    F -->|"Yes"| H["Generated Lean Proof"]
    H -->|"Lean 4 Kernel + #print axioms"| I{"Verified?"}
    I -->|"PASS"| J["VERIFIED + JSON Report"]
    I -->|"FAIL"| K["Counterexample Refutation"]
    K -->|"Proved in Lean"| L["REFUTED"]
    K -->|"None Found"| M["INCONCLUSIVE"]
```

## How It Works

1. **How machine code becomes data inside Lean**: `swift-verify` parses the Mach-O binary (`LC_SEGMENT_64`, `LC_SYMTAB`, `LC_FUNCTION_STARTS`, `LC_UUID`), demangles Swift symbols, extracts the exact raw 32-bit little-endian ARM64 instruction words from `__TEXT,__text`, and emits a Lean `MachineCode` value (`baseAddr : BitVec 64`, `words : List (BitVec 32)`). Disassembly (`llvm-objdump`) is shown only for human inspection — raw bytes are authoritative.
2. **How the ARM64 instruction model works**: `Lean/SwiftVerify/{CPU,Decode,Execute}.lean` models 64-bit registers (`X0..X30`), 32-bit zero-extending aliases (`W0..W30`), `XZR`/`WZR`, `SP`, `PC`, `NZCV` flags, and `RET`. `decode : BitVec 32 → DecodeResult` decodes raw machine-code words directly; any unmodeled opcode returns `.unsupported` (never silently ignored).
3. **How symbolic execution works**: `executeProgram` steps through `MachineCode` starting from an **arbitrary** caller CPU state `s0 : CPUState` with symbolic `BitVec 64` inputs in `X0` (and `X1`). Every step decodes the concrete machine-code word via `rfl` and applies `execInstruction` symbolically.
4. **How specifications differ from implementations**: Independent specifications in `Lean/Specifications/*.lean` express the intended mathematical behavior (e.g., `doubleSpec x := x * 2#64`, `isEvenSpec x := x.toNat % 2 == 0`) with zero imports from the machine-code model.
5. **How Lean checks proofs**: The Lean 4 kernel checks universally quantified theorems (`∀ s0 x, ...`) covering all $2^{64}$ (or $2^{128}$) inputs. Every theorem is audited with `#print axioms` to guarantee zero `sorry` and only Lean's standard axioms (`propext`, `Classical.choice`, `Quot.sound`).

## Quick Start (One-Command Demo)

Run the entire end-to-end pipeline — Swift compilation, Mach-O extraction, Lean 4 proof checking, all 5 positive tests, the deliberately buggy negative test (`REFUTED`), and an ARM64 iOS `.ipa` verification:

```bash
./Scripts/demo.sh
```

## Reproducible Commands

### 1. Build SwiftVerify
```bash
swift build -c release
```

### 2. Compile Swift ARM64 Test Fixtures
```bash
(cd Fixtures/SwiftFunctions && swift build -c release)
```

### 3. Inspect and Extract Machine Code
```bash
.build/release/swift-verify inspect Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture
.build/release/swift-verify functions Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture
.build/release/swift-verify extract Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture --function double
```

### 4. Run Lean 4 Proof Suite Directly
```bash
(cd Lean && lake build SwiftVerify Specifications Generated Proofs)
```

### 5. Run Positive Verification (All 5 Functions)
```bash
.build/release/swift-verify verify-all \
  Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture \
  --spec-dir Lean/Specifications \
  --report Reports/fixtures-report.json
```

### 6. Run Negative Test (Deliberately Buggy `double`: `x &* 3`)
```bash
.build/release/swift-verify verify \
  Fixtures/SwiftFunctions/.build/release/SwiftFunctionsBuggyFixture \
  --function double \
  --spec Lean/Specifications/Double.lean \
  --report Reports/buggy-double-report.json
```
Expected result: `Result: REFUTED` with Lean-checked counterexample `input=1, actual=3, expected=2`.

### 7. Build and Verify an ARM64 iOS Development IPA
```bash
./Fixtures/ExampleApp/build-ipa.sh
.build/release/swift-verify inspect Fixtures/ExampleApp/build/ExampleApp.ipa \
  --dsym Fixtures/ExampleApp/build/ExampleApp.dSYM
.build/release/swift-verify verify-all Fixtures/ExampleApp/build/ExampleApp.ipa \
  --spec-dir Lean/Specifications \
  --dsym Fixtures/ExampleApp/build/ExampleApp.dSYM \
  --report Reports/ios-ipa-report.json
```

### 8. Run Swift Unit Tests
```bash
swift test
```

## Adding a New Swift Function & Specification

1. Add your `@inline(never) public func ...` to a Swift target and compile with `-O` for ARM64.
2. Create an independent specification file in `Lean/Specifications/<Name>.lean` (e.g., `Triple.lean`):
   ```lean
   /-
     Independent Formal Specification: `triple`
     Intended requirement: for every 64-bit unsigned integer `x`, return `3 * x` modulo 2^64.
   -/
   namespace Specifications

   def tripleSpec (x : BitVec 64) : BitVec 64 :=
     x * 3#64

   end Specifications
   ```
3. Build specifications (`cd Lean && lake build Specifications`) and run:
   ```bash
   .build/release/swift-verify verify <binary> --function triple --spec Lean/Specifications/Triple.lean
   ```

## Documentation

- [docs/research.md](docs/research.md) — Investigation of DeepMind `arm64-semantics` and `LNSym`
- [docs/architecture.md](docs/architecture.md) — Pipeline and module architecture
- [docs/trusted-computing-base.md](docs/trusted-computing-base.md) — TCB boundary, axioms, and guarantees
- [docs/limitations.md](docs/limitations.md) — Current limitations and future research directions
- [PROGRESS.md](PROGRESS.md) — Milestone tracking and technical decisions
