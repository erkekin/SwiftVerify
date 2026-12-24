import SwiftVerify
import Specifications.Add
import Generated.FixtureCode

namespace Proofs

open SwiftVerify Specifications Generated

/-- Formal verification of compiled Swift `add(_ x: UInt64, _ y: UInt64) -> UInt64`. -/
theorem add_correct : SatisfiesBinaryUInt64 addCode 4 addSpec := by
  intro s0 x y
  simp [executeProgram, addCode, addSpec, decode]
  apply BitVec.eq_of_toNat_eq
  simp [BitVec.toNat_add]
  omega

#print axioms add_correct

end Proofs
