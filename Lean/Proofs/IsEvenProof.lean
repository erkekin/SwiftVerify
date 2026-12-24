import SwiftVerify
import Specifications.IsEven
import Generated.FixtureCode

namespace Proofs

open SwiftVerify Specifications Generated

/-- Formal verification of compiled Swift `isEven(_ x: UInt64) -> Bool`. -/
theorem isEven_correct : SatisfiesUnaryBool isEvenCode 6 isEvenSpec := by
  intro s0 x
  have hd0 : decode 0xf240001f#32 = .ok (.logicalImm true .ands ⟨31, by decide⟩ ⟨0, by decide⟩ 1#64) := rfl
  have hd1 : decode 0x1a9f17e0#32 = .ok (.condSelect false .csinc 1#4 ⟨0, by decide⟩ ⟨31, by decide⟩ ⟨31, by decide⟩) := rfl
  have hd2 : decode 0xd65f03c0#32 = .ok (.ret ⟨30, by decide⟩) := rfl
  rw [executeProgram_step (by rfl) (by simp [isEvenCode]) hd0]
  rw [executeProgram_step (by rfl) (by simp [isEvenCode]) hd1]
  rw [executeProgram_step (by rfl) (by simp [isEvenCode]) hd2]
  rw [executeProgram_done (by rfl)]
  refine ⟨_, rfl, ?_⟩
  simp [isEvenSpec]
  have hmod : (x &&& 1#64) = 0#64 ↔ x.toNat % 2 = 0 := by
    constructor
    · intro h
      have h' := congrArg BitVec.toNat h
      simp [BitVec.toNat_and] at h'
      have ha : x.toNat &&& 1 = x.toNat % 2 := by
        simp [Nat.and_two_pow_sub_one_eq_mod x.toNat 1]
      omega
    · intro h
      apply BitVec.eq_of_toNat_eq
      simp [BitVec.toNat_and]
      have ha : x.toNat &&& 1 = x.toNat % 2 := by
        simp [Nat.and_two_pow_sub_one_eq_mod x.toNat 1]
      omega
  by_cases heven : x.toNat % 2 = 0
  · have hz : (x &&& 1#64) = 0#64 := hmod.mpr heven
    simp [heven, hz]
  · have hnz : (x &&& 1#64) ≠ 0#64 := fun h => heven (hmod.mp h)
    simp [heven, hnz]

#print axioms isEven_correct

end Proofs
