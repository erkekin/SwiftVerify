# Research: Formal ARM64 Verification in Lean 4

This document summarizes our investigation of Google DeepMind's `code-verification` (`arm64-semantics`) and AWS/LeanProver's `LNSym`, and explains how their methodology informs the architecture of **SwiftVerify** for macOS/iOS ARM64 Mach-O binaries.

## 1. Environment Summary

Verified on local Apple Silicon (`arm64`) macOS host:
- **Swift / swiftc**: Apple Swift 6.4 (`arm64-apple-macosx27.2.0`)
- **Xcode**: Xcode 27.1 (`iphoneos27.1`, `macosx27.0`, `iphonesimulator27.1` SDKs available)
- **Binary tools**: `otool` (`cctools-1040`, LLVM 21.0.0), `nm` (Apple LLVM 21.0.0), `xcrun llvm-objdump`
- **Lean 4**: Lean `4.33.1` (`/opt/homebrew/bin/lean`), Lake `5.0.0`, Elan `4.4.0`
- **Other**: `git 2.54.0`, `python3 3.14.7`

## 2. Analysis of Existing Lean 4 ARM64 Frameworks

### 2.1 Google DeepMind `code-verification` (`arm64-semantics`)

Repository: `https://github.com/google-deepmind/code-verification/tree/main/arm64-semantics`
Toolchain: `leanprover/lean4:v4.36.0` (uses the Lean 4 `module` system).

1. **Instruction representation**: Inductive AST in `Arm64/Trusted/ISA/Syntax.lean` (plus `SveSyntax.lean`), covering scalar AArch64, SIMD/FP, and SVE instructions.
2. **Decoding**: `Arm64/Trusted/ISA/Decode.lean` decodes raw 32-bit little-endian instruction words (`BitVec 32`) fetched from executable memory (`CpuProgram.fetchMem`) at 4-byte aligned addresses.
3. **CPU state**: `Arm64/Trusted/ISA/State.lean` defines `CpuState OsExt VmExt`, parameterized over OS and virtual-memory extensions. Registers are 64-bit `BitVec 64` values, condition flags (`NZCV`), `PC`, `SP`, SIMD registers, and byte-addressed memory with read/write/execute/frozen permissions.
4. **Execution & symbolic reasoning**: Small-step operational semantics (`Arm64/Trusted/ISA/Eval.lean`, `Arm64/Trusted/ISA/Semantics.lean`) defines `Step`, `Steps`, `StepsUntil`, and `StepReaches`. Untrusted proof infrastructure in `ProofLib/` provides Hoare logic (`SepProp`, `Hoare`, `ABI`) whose soundness is kernel-proved down to `Arm64.Step`.
5. **Correctness theorems**: Top-level specifications in `CaseStudies/<Target>/Spec/Top.lean` import **only** `Arm64/Trusted/` (zero program logic in the TCB). Whole-binary theorems use `ElfRunsTo` over `ProcessOutcome`. An automated `tcb-map` enforces that trusted modules never import untrusted modules, and `scripts/axiom-audit` checks that theorems use only Lean's standard axioms (`propext`, `Quot.sound`, `Classical.choice`).
6. **Linux / ELF dependencies**: `Arm64/Trusted/Process/`, `Arm64/Trusted/Linux/`, `Arm64/Trusted/Syscalls/`, `AsmCore/Linux/`, and `tools/elf2lean` are specific to static Linux ELF64 executables and Linux syscalls (`SVC #0`).
7. **Reusability for Mach-O**: The ISA core (`Arm64/Trusted/ISA/`) is deliberately OS-parametric (`CpuState OsExt VmExt` and `CpuProgram OsExt VmExt` default `svc` to an architectural trap with zero Linux imports). The ISA semantics and proof methodology transfer directly to Mach-O.
8. **Standalone instruction sequence verification**: Yes. Because `CpuProgram.fetchMem` only needs immutable executable bytes at 4-byte aligned addresses and `Step` is pure for non-`SVC` instructions, a pure leaf function's ARM64 instruction sequence can be verified completely independently of any OS model.

### 2.2 LeanProver / AWS `LNSym`

Repository: `https://github.com/leanprover/LNSym`
Toolchain: `leanprover/lean4:v4.35.0`.

1. **Instruction representation**: Structured inductive types in `Arm/Insts/` grouped by ARMv8 encoding class (`DataProcImmInst`, `DataProcRegInst`, `BranchInst`, `DataProcSFPInst`, etc.).
2. **Decoding**: `Arm/Decode.lean` and `Arm/Decode/` decode 32-bit `BitVec 32` words into `Option ArmInst`.
3. **CPU state**: `Arm/State.lean` defines `ArmState` using functional arrays (`Store α β := α → β`) with `read_store` / `write_store` simp lemmas for registers, flags, `pc`, memory, and an immutable `Program` map (`BitVec 64 → Option (BitVec 32)`).
4. **Symbolic execution**: `Arm/Exec.lean` defines an executable `exec_inst : ArmInst → ArmState → ArmState` and multi-step `run`. Custom tactics (`Tactics/`) step symbolically through instruction sequences, rewriting state lookups and discharging bitvector goals via `bv_decide` (verified bit-blasting + SAT) or `simp`.
5. **Correctness theorems**: Expressed as universally quantified equalities/postconditions over `run n s` for all symbolic initial states `s` satisfying input preconditions (e.g., `Specs/SHA512.lean`, `Specs/AESArm.lean`).
6. **Linux / ELF dependencies**: Minimal — only the optional ELF loader tests (`AWSLCELFTests.lean`) depend on ELF.
7. **Reusability for Mach-O**: Very high for the ISA and symbolic simulation pattern; only the binary extraction front-end needs to be Mach-O instead of ELF.
8. **Standalone instruction sequence verification**: Yes — LNSym's primary use case is verifying standalone compiled cryptographic/utility functions loaded into a `Program` map with no OS model.

## 3. Architectural Decision for SwiftVerify

Both DeepMind's `arm64-semantics` (requiring Lean `v4.36.0` + Rust toolchain + large Lake dependency graph) and `LNSym` (requiring Lean `v4.35.0` + Mathlib/C-cosim infrastructure) pin newer Lean toolchains than our local `Lean 4.33.1` and pull in large transitive builds.

Therefore, for this proof-of-concept we will:
1. **Build a clean, modular, self-contained Lean 4.33.1 ARM64 model** (`Lean/SwiftVerify/`) inspired directly by DeepMind's TCB separation and LNSym's executable `Program`-map symbolic simulator.
2. **Keep the interface modular** (`CPU.lean`, `Decode.lean`, `Execute.lean`, `CallingConvention.lean`, `Correctness.lean`) so the ISA backend can later be swapped for DeepMind's `Arm64.Trusted.ISA` or `LNSym`'s `Arm` without changing the Mach-O extractor, generated machine-code modules, or independent specifications.
3. **Decode strictly from raw 32-bit ARM64 instruction words (`BitVec 32`)**, returning an explicit `.unsupported` error for any unmodeled opcode — never silently skipping or treating unknown instructions as no-ops.
4. **Audit every theorem with `#print axioms`** to guarantee zero `sorry`, zero custom axioms, and full transparency of the Trusted Computing Base.
