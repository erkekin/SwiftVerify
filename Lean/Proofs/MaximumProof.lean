import SwiftVerify
import Specifications.Maximum
import Generated.FixtureCode

namespace Proofs

open SwiftVerify Specifications Generated

/-- Formal verification of compiled Swift `maximum(_ x: UInt64, _ y: UInt64) -> UInt64`. -/
theorem maximum_correct : SatisfiesBinaryUInt64 maximumCode 6 maximumSpec := by
  intro s0 x y
  have hd0 : decode 0xeb00003f#32 = .ok (.addSubReg true true true .lsl 0 ⟨31, by decide⟩ ⟨1, by decide⟩ ⟨0, by decide⟩) := rfl
  have hd1 : decode 0x9a808020#32 = .ok (.condSelect true .csel 8#4 ⟨0, by decide⟩ ⟨1, by decide⟩ ⟨0, by decide⟩) := rfl
  have hd2 : decode 0xd65f03c0#32 = .ok (.ret ⟨30, by decide⟩) := rfl
  rw [executeProgram_step (by rfl) (by simp [maximumCode]) hd0]
  rw [executeProgram_step (by rfl) (by simp [maximumCode]) hd1]
  rw [executeProgram_step (by rfl) (by simp [maximumCode]) hd2]
  rw [executeProgram_done (by rfl)]
  refine ⟨_, rfl, ?_⟩
  simp [maximumSpec]
  have hx := x.isLt
  have hy := y.isLt
  by_cases hgt : y.toNat < x.toNat
  · simp [hgt]
    intro h1 _
    omega
  · by_cases heq : y.toNat = x.toNat
    · have hxeq : x = y := BitVec.eq_of_toNat_eq heq.symm
      subst hxeq
      simp
    · simp [hgt]
      intro h
      have h0 := h (by omega)
      have h0' := congrArg BitVec.toNat h0
      simp at h0'
      omega

#print axioms maximum_correct

end Proofs
