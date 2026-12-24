# Trusted Computing Base (TCB) & Proof Integrity

A formal verification result is only as trustworthy as its Trusted Computing Base (TCB). Following DeepMind's `arm64-semantics` methodology, SwiftVerify keeps its TCB small, explicit, and auditable.

## What Is Trusted

1. **Lean 4 Kernel & Standard Axioms**:
   - Every verified theorem is audited with `#print axioms`.
   - All fixture proofs in `Lean/Proofs/` and all dynamically verified proofs depend **only** on Lean's standard mathematical axioms:
     - `propext` (propositional extensionality)
     - `Classical.choice` (axiom of choice)
     - `Quot.sound` (quotient soundness)
   - Zero `sorry`, zero `admit`, zero custom axioms, and zero `Lean.ofReduceBool` / `Lean.trustCompiler` dependencies.
2. **ARM64 ISA Semantics (`Lean/SwiftVerify/{CPU,Decode,Execute}.lean`)**:
   - Defines bit-level decoding and operational semantics for the modeled subset of AArch64.
   - Modeled directly from the ARMv8-A Architecture Reference Manual.
   - Any unmodeled instruction encoding returns `DecodeResult.unsupported` — never silently skipped or treated as a no-op.
3. **Calling Convention & Correctness Predicates (`Lean/SwiftVerify/{CallingConvention,Correctness}.lean`)**:
   - Assumes Swift/AAPCS64 leaf calling convention: arguments in `X0`/`X1`, 64-bit integer return in `X0`, `Bool` return in `W0`/`X0` (`0` or `1`), and return via `RET X30`.
   - Leaves all unrelated registers, `SP`, and initial `NZCV` flags completely unconstrained (`∀ s0 : CPUState`).
4. **Independent Specifications (`Lean/Specifications/*.lean`)**:
   - Must accurately capture the user's intended mathematical requirement.
   - Specifications do not import any machine-code definitions.
5. **Mach-O / IPA Extraction (`Sources/MachOReader/`, `Sources/ARM64Extractor/`)**:
   - Assumed to extract the exact unmodified bytes of the named function from the target binary.
   - Validated via automated unit tests comparing extracted words against `llvm-objdump`, and via `LC_UUID` checks when loading `.dSYM` bundles.

## What Is NOT Trusted (Untrusted)

- Proof tactics and proof generation logic in `Sources/LeanBridge/` — if proof generation has a bug, the Lean 4 kernel rejects the proof.
- Disassembly output from `llvm-objdump` — strictly for human inspection; never parsed into semantics.
- The Swift compiler (`swiftc`) and LLVM optimizer — **this is the key win of binary-level verification**: even if `swiftc` or LLVM has an optimization bug, verification operates on the compiled ARM64 machine code itself, so miscompilations are caught (as demonstrated by the negative test fixture).

## What Is and Is Not Guaranteed

### Formally Guaranteed on `VERIFIED`
- Every 32-bit machine-code word of the extracted function decoded cleanly under `SwiftVerify.decode`.
- Symbolic execution under the formal ARM64 model terminates cleanly at `RET` within the step bound.
- For **all** $2^{64}$ (or $2^{128}$ for 2-argument functions) possible inputs and **all** arbitrary initial CPU states, the returned register value equals the independent specification.

### Not Guaranteed
- Dynamic linker behavior, dyld rebasing, code-signing integrity at runtime, or hardware CPU errata.
- Memory/heap/stack safety, concurrency, or side effects outside the pure register-level leaf model.
- Functions containing unmodeled ARM64 instructions (these are explicitly rejected as `UNSUPPORTED`).
