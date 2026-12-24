import SwiftVerify
import Specifications.Double
import Generated.FixtureCode

namespace Proofs

open SwiftVerify Specifications Generated

/-- Concrete counterexample: on `x = 1`, buggy `double` (`x &* 3`) returns `3 ≠ 2`. -/
theorem double_buggy_refuted : RefutesUnaryUInt64 doubleBuggyCode 4 doubleSpec 1#64 := by
  intro s0
  simp [executeProgram, doubleBuggyCode, doubleSpec, decode]

/-- Therefore the buggy compiled binary CANNOT satisfy `doubleSpec`. -/
theorem double_buggy_not_correct : ¬ SatisfiesUnaryUInt64 doubleBuggyCode 4 doubleSpec := by
  intro hSat
  obtain ⟨sFinal, hExec, hVal⟩ := hSat ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩ 1#64
  obtain ⟨sFinal', hExec', hNeq⟩ := double_buggy_refuted ⟨fun _ => 0#64, 0#64, 0#64, {}, false⟩
  rw [hExec] at hExec'
  injection hExec' with hEq
  subst hEq
  exact hNeq hVal

/-- Negative decoder test: unmodeled ARM64 encoding `0x00000000` (UDF #0) is explicitly rejected. -/
theorem unsupported_instruction_rejected :
    ∃ reason, decode 0x00000000#32 = .unsupported 0x00000000#32 reason := by
  refine ⟨_, rfl⟩

#print axioms double_buggy_refuted
#print axioms double_buggy_not_correct
#print axioms unsupported_instruction_rejected

end Proofs
