/-
  Independent Formal Specification: `double`
  Intended requirement: for every 64-bit unsigned integer `x`,
  return `2 * x` modulo 2^64 (Swift wrapping multiplication `x &* 2`).
-/
namespace Specifications

def doubleSpec (x : BitVec 64) : BitVec 64 :=
  x * 2#64

end Specifications
