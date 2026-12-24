# SwiftVerify Progress

## Milestones

- [x] **Phase 1 — Environment & Research**: Inspected macOS ARM64 toolchain (`swift 6.4`, `lean 4.33.1`, `lake 5.0.0`, `Xcode 27.1`, `otool`, `nm`, `xcrun llvm-objdump`). Researched DeepMind `arm64-semantics` and `LNSym`; documented findings and modular architecture decision in [docs/research.md](docs/research.md).
- [x] **Phase 2 — Swift Test Fixtures**: Created and compiled `Fixtures/SwiftFunctions` (`double`, `add`, `increment`, `maximum`, `isEven`) + negative fixture (`SwiftFunctionsBuggyFixture` with `x &* 3`). Inspected actual ARM64 machine code and documented in [Fixtures/SwiftFunctions/README.md](Fixtures/SwiftFunctions/README.md).
- [x] **Phase 3 — Mach-O Extractor CLI (`swift-verify`)**: Implemented native Swift Mach-O parser (thin & universal/fat, `__TEXT,__text`, `LC_SYMTAB`, `LC_UUID`, `LC_FUNCTION_STARTS`, IPA + dSYM UUID check), Swift symbol demangling, JSON export, and unit tests (`swift test` passing). Validated against `llvm-objdump` on both linked executables and `.o` object files.
- [x] **Phase 4 — Lean 4 ARM64 Semantics**: Formalized `CPU`, `Decode`, `Execute`, `CallingConvention`, and `Correctness` in `Lean/SwiftVerify/` using `BitVec` with explicit `DecodeResult.unsupported` rejection for unmodeled instructions.
- [x] **Phase 5 — Formal Specifications**: Wrote independent Lean 4 specifications in `Lean/Specifications/` for `double`, `add`, `increment`, `maximum`, and `isEven`.
- [x] **Phase 6 — Machine-Code Proofs**: Connected actual extracted ARM64 words from `SwiftFunctionsFixture` to Lean and proved universal correctness for all 5 functions (`double_correct`, `add_correct`, `increment_correct`, `maximum_correct`, `isEven_correct`) over arbitrary initial CPU states.
- [x] **Phase 7 — Proof Integrity & Negative Tests**: Verified via `#print axioms` that all 8 theorems depend ONLY on standard Lean axioms (`propext`, `Classical.choice`, `Quot.sound`) with zero `sorry` and zero `Lean.ofReduceBool`. Proved concrete counterexample (`double_buggy_refuted`, `x = 1`), formal non-satisfaction (`double_buggy_not_correct`), and explicit decoder rejection (`unsupported_instruction_rejected`).
- [x] **Phase 8 — CLI Verification Integration**: Implemented `swift-verify verify` and `swift-verify verify-all` with dynamic Lean proof generation, `#print axioms` auditing, automatic concrete counterexample refutation (`REFUTED` vs `VERIFIED` vs `UNSUPPORTED` vs `INCONCLUSIVE` vs `ERROR`), and JSON report generation. All 5/5 positive functions VERIFIED and buggy `double` (`x &* 3`) REFUTED (`input=1, actual=3, expected=2`).
- [x] **Phase 9 — iOS IPA Support**: Created minimal UIKit ARM64 iOS app (`Fixtures/ExampleApp/`), built unsigned ARM64 device executable (`iphoneos` SDK) + matching `.dSYM` + `ExampleApp.ipa`, verified UUID matching and UUID mismatch rejection, and formally verified all 5/5 functions directly inside `ExampleApp.ipa`.
- [x] **Phase 10 — Documentation & Demo**: Wrote `README.md`, `docs/architecture.md` (with Mermaid diagram), `docs/trusted-computing-base.md`, `docs/limitations.md`, expanded Swift unit tests (5/5 passing), and verified end-to-end `./Scripts/demo.sh` (exit code 0 in 27s).

## Technical Decisions

- **Local Lean 4.33.1 self-contained ARM64 model**: DeepMind's `arm64-semantics` pins Lean 4.36.0 and `LNSym` pins Lean 4.35.0. We implement a clean, modular ARM64 ISA model in Lean 4.33.1 following their exact TCB/execution separation so it builds fast offline and can be swapped out later.
- **Authoritative raw bytes**: Machine-code extraction outputs raw 32-bit ARM64 instruction words; disassembly is strictly for human inspection.

## Blockers

- None currently.
