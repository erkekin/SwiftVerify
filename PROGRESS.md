# SwiftVerify Progress

## Milestones

- [x] **Phase 1 — Environment & Research**: Inspected macOS ARM64 toolchain (`swift 6.4`, `lean 4.33.1`, `lake 5.0.0`, `Xcode 27.1`, `otool`, `nm`, `xcrun llvm-objdump`). Researched DeepMind `arm64-semantics` and `LNSym`; documented findings and modular architecture decision in [docs/research.md](docs/research.md).
- [x] **Phase 2 — Swift Test Fixtures**: Created and compiled `Fixtures/SwiftFunctions` (`double`, `add`, `increment`, `maximum`, `isEven`) + negative fixture (`SwiftFunctionsBuggyFixture` with `x &* 3`). Inspected actual ARM64 machine code and documented in [Fixtures/SwiftFunctions/README.md](Fixtures/SwiftFunctions/README.md).
- [x] **Phase 3 — Mach-O Extractor CLI (`swift-verify`)**: Implemented native Swift Mach-O parser (thin & universal/fat, `__TEXT,__text`, `LC_SYMTAB`, `LC_UUID`, `LC_FUNCTION_STARTS`, IPA + dSYM UUID check), Swift symbol demangling, JSON export, and unit tests (`swift test` passing). Validated against `llvm-objdump` on both linked executables and `.o` object files.
- [ ] **Phase 4 — Lean 4 ARM64 Semantics**: Formalize `CPU`, `Decode`, `Execute`, `CallingConvention`, and `Correctness` in Lean 4 using `BitVec` with explicit unsupported instruction handling.
- [ ] **Phase 5 — Formal Specifications**: Write independent Lean 4 specifications for `double`, `add`, `increment`, `maximum`, `isEven`.
- [ ] **Phase 6 — Machine-Code Proofs**: Connect extracted ARM64 bytes to Lean and prove universal functional correctness for all 5 functions.
- [ ] **Phase 7 — Proof Integrity & Negative Tests**: Audit `#print axioms` (zero `sorry`), verify negative fixture (`x &* 3`) fails proof and prove concrete counterexample (`REFUTED` vs `VERIFIED` vs `UNSUPPORTED` vs `INCONCLUSIVE` vs `ERROR`).
- [ ] **Phase 8 — CLI Verification Integration**: Implement `swift-verify verify` and `swift-verify verify-all` with human-readable and JSON reports.
- [ ] **Phase 9 — iOS IPA Support**: Build minimal ARM64 iOS app fixture, package unsigned `.ipa`, support IPA + Info.plist + Mach-O + dSYM UUID verification in `swift-verify`.
- [ ] **Phase 10 — Documentation & Demo**: Write comprehensive `README.md`, `docs/architecture.md`, `docs/trusted-computing-base.md`, `docs/limitations.md`, and `./Scripts/demo.sh`.

## Technical Decisions

- **Local Lean 4.33.1 self-contained ARM64 model**: DeepMind's `arm64-semantics` pins Lean 4.36.0 and `LNSym` pins Lean 4.35.0. We implement a clean, modular ARM64 ISA model in Lean 4.33.1 following their exact TCB/execution separation so it builds fast offline and can be swapped out later.
- **Authoritative raw bytes**: Machine-code extraction outputs raw 32-bit ARM64 instruction words; disassembly is strictly for human inspection.

## Blockers

- None currently.
