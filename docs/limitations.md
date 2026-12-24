# Limitations and Future Research

## Current Prototype Limitations

1. **ISA Subset**: `Lean/SwiftVerify/Decode.lean` currently models the pure register-level integer/logic/conditional-select subset (`ADD`/`ADDS`/`SUB`/`SUBS` imm & shifted reg, `UBFM` (`LSL`/`LSR`), logical imm & shifted reg, `CSEL`/`CSINC`/`CSINV`/`CSNEG` (`CSET`), `MOVZ`, and `RET`). Loads/stores, branches, floating-point/SIMD, and system calls return `UNSUPPORTED`.
2. **Memory Model**: The current `CPUState` models architectural registers, `SP`, `PC`, and `NZCV` flags, without a byte-addressed heap/stack memory model.
3. **Control Flow**: Straight-line leaf functions (including branchless conditional moves like `CSEL`/`CSET`) are supported; loops and multi-block branches are not yet supported.
4. **iOS IPA Builds**: The prototype targets locally built, unsigned ARM64 iOS device binaries (`iphoneos` SDK) and matching `.dSYM` bundles. It does not handle FairPlay-encrypted App Store binaries or DRM.
5. **Proof Automation**: Dynamic proof generation handles arithmetic, shift, comparison, conditional select, and parity properties automatically; more complex specifications may require custom tactic hints or `bv_decide` (with explicit `Lean.ofReduceBool` documentation).

## Future Research Directions

- **Swapping in DeepMind's `arm64-semantics` or `LNSym`**: Because `MachOReader`, `ARM64Extractor`, `Specifications`, and `LeanBridge` are decoupled from `Lean/SwiftVerify/`, upgrading to Lean 4.36+ allows replacing the simplified ISA backend with DeepMind's full AArch64 ISA (`Arm64.Trusted.ISA`) validated against QEMU/Unicorn/Sail.
- **Conditional Branches & CFG Verification**: Extend `Decode`/`Execute` with `B`, `B.cond`, `CBZ`/`CBNZ`, `TBZ`/`TBNZ`, and `BL`, using Hoare-logic / symbolic-path-splitting rules (as in `ProofLib/Logic/Hoare.lean`).
- **Loops and Loop Invariants**: Support bounded unrolling for fixed-trip-count loops and user-supplied or AI-synthesized loop invariants for unbounded loops.
- **Structs, Enums, and Optional Values**: Model Swift's multi-register aggregate return ABI (e.g., `X0`/`X1` pairs, spare-bit enum tags for `Optional<T>`, and indirect return via `X8`).
- **Memory Safety & Array Bounds**: Add a permission-tagged byte-addressed memory model (read/write/execute/frozen, as in DeepMind's `Arm64.Trusted.ISA.Memory`) and separation logic (`SepProp`) to verify pointer validity and slice/array bounds checks.
- **Swift Integer Overflow Traps**: Standard Swift arithmetic (`+`, `-`, `*`) emits `ADDS`/`SUBS` + `B.VS` + `BRK #1` (overflow trap) rather than wrapping `&+`/`&*`. Formalizing `BRK` as an explicit trap outcome enables proving either *absence of overflow traps* under preconditions or *exact trap-on-overflow* contracts.
- **ARC (Automatic Reference Counting)**: Model `swift_retain` / `swift_release` call contracts to verify reference-count preservation and absence of use-after-free.
- **Swift SIL Verification**: Combine SIL-level verification (closer to Swift types and generics) with ARM64 machine-code verification to bridge source-level proofs and compiled binaries.
- **Xcode Build Phase & CI Integration**: Run `swift-verify verify-all` as a post-build Xcode script phase or GitHub Actions workflow on macOS runners, failing CI builds whenever a verified function's compiled machine code regresses or becomes `REFUTED`.
