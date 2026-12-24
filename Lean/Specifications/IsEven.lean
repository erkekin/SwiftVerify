/-
  Independent Formal Specification: `isEven`
  Intended requirement: for every 64-bit unsigned integer `x`,
  return `true` iff `x` is divisible by 2 (`x.toNat % 2 == 0`).
-/
namespace Specifications

def isEvenSpec (x : BitVec 64) : Bool :=
  x.toNat % 2 == 0

end Specifications
