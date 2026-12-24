import SwiftVerify
import Specifications.Double
import Generated.FixtureCode

namespace Proofs

open SwiftVerify Specifications Generated

/-- Formal verification of compiled Swift `double(_ x: UInt64) -> UInt64`. -/
theorem double_correct : SatisfiesUnaryUInt64 doubleCode 4 doubleSpec := by
  intro s0 x
  have hd0 : decode 0xd37ff800#32 = .ok (.ubfm true ⟨0, by decide⟩ ⟨0, by decide⟩ 63 62) := rfl
  have hd1 : decode 0xd65f03c0#32 = .ok (.ret ⟨30, by decide⟩) := rfl
  rw [executeProgram_step (by rfl) (by simp [doubleCode]) hd0]
  rw [executeProgram_step (by rfl) (by simp [doubleCode]) hd1]
  rw [executeProgram_done (by rfl)]
  refine ⟨_, rfl, ?_⟩
  simp [doubleSpec]
  apply BitVec.eq_of_toNat_eq
  simp [BitVec.toNat_shiftLeft, BitVec.toNat_and, BitVec.toNat_mul, Nat.shiftLeft_eq]
  have hmask : x.toNat &&& 9223372036854775807 = x.toNat % 2 ^ 63 := by
    simpa using Nat.and_two_pow_sub_one_eq_mod x.toNat 63
  rw [hmask]
  have hx := x.isLt
  omega

#print axioms double_correct

end Proofs
