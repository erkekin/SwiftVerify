/-
  SwiftVerify — Trusted Computing Base: ARM64 / Swift Calling Convention

  Constructs initial CPU states from an arbitrary caller state `s0`,
  constraining ONLY the ABI-specified inputs (X0, X1, PC, returned=false)
  while leaving all other registers, SP, and flags completely unconstrained.
-/
import SwiftVerify.CPU
import SwiftVerify.Execute

namespace SwiftVerify

/-- Construct initial state for a 1-argument `(UInt64) -> _` function from arbitrary `s0`. -/
@[simp]
def initState1 (s0 : CPUState) (baseAddr : BitVec 64) (x : BitVec 64) : CPUState :=
  let s1 := s0.writeReg ⟨0, by decide⟩ x
  { s1 with pc := baseAddr, returned := false }

/-- Construct initial state for a 2-argument `(UInt64, UInt64) -> _` function from arbitrary `s0`. -/
@[simp]
def initState2 (s0 : CPUState) (baseAddr : BitVec 64) (x y : BitVec 64) : CPUState :=
  let s1 := s0.writeReg ⟨0, by decide⟩ x
  let s2 := s1.writeReg ⟨1, by decide⟩ y
  { s2 with pc := baseAddr, returned := false }

/-- Extract the 64-bit `UInt64` return value from `X0`. -/
@[simp]
def returnUInt64 (s : CPUState) : BitVec 64 :=
  s.readReg ⟨0, by decide⟩

/--
  Extract a Swift `Bool` return value from `W0` (bit 0 of `X0`).
  Per Swift ARM64 ABI, `Bool` is returned as 0 (`false`) or 1 (`true`) in `W0`
  (zero-extended to `X0` when written via 32-bit instructions such as `cset w0, eq`).
-/
@[simp]
def returnBool (s : CPUState) : Bool :=
  (s.readReg ⟨0, by decide⟩ &&& 1#64) == 1#64

end SwiftVerify
