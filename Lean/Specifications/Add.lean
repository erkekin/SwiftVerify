/-
  Independent Formal Specification: `add`
  Intended requirement: for all 64-bit unsigned integers `x` and `y`,
  return `(x + y)` modulo 2^64 (Swift wrapping addition `x &+ y`).
-/
namespace Specifications

def addSpec (x y : BitVec 64) : BitVec 64 :=
  x + y

end Specifications
