/-
  Independent Formal Specification: `increment`
  Intended requirement: for every 64-bit unsigned integer `x`,
  return `(x + 1)` modulo 2^64 (Swift wrapping addition `x &+ 1`).
-/
namespace Specifications

def incrementSpec (x : BitVec 64) : BitVec 64 :=
  x + 1#64

end Specifications
