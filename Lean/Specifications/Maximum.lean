/-
  Independent Formal Specification: `maximum`
  Intended requirement: for all 64-bit unsigned integers `x` and `y`,
  return `x` if `x > y` (unsigned), else `y`.
-/
namespace Specifications

def maximumSpec (x y : BitVec 64) : BitVec 64 :=
  if x.toNat > y.toNat then x else y

end Specifications
