import SwiftVerify
import Specifications.Increment
import Generated.FixtureCode

namespace Proofs

open SwiftVerify Specifications Generated

/-- Formal verification of compiled Swift `increment(_ x: UInt64) -> UInt64`. -/
theorem increment_correct : SatisfiesUnaryUInt64 incrementCode 4 incrementSpec := by
  intro s0 x
  simp [executeProgram, incrementCode, incrementSpec, decode]
  apply BitVec.eq_of_toNat_eq
  simp [BitVec.toNat_add]

#print axioms increment_correct

end Proofs
