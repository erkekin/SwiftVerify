/-
  SwiftVerify — Trusted Computing Base: Correctness Predicates

  Defines what it means for compiled ARM64 machine code to satisfy an
  independent functional specification for ALL inputs and ALL arbitrary
  initial CPU states.
-/
import SwiftVerify.CallingConvention

namespace SwiftVerify

/--
  A unary `UInt64 -> UInt64` compiled function `code` satisfies `spec` iff
  for every arbitrary initial CPU state `s0` and every 64-bit input `x`,
  executing `code` decodes every instruction, terminates cleanly via `RET`,
  and returns `spec x` in `X0`.
-/
def SatisfiesUnaryUInt64 (code : MachineCode) (fuel : Nat) (spec : BitVec 64 → BitVec 64) : Prop :=
  ∀ (s0 : CPUState) (x : BitVec 64),
    ∃ sFinal,
      executeProgram code fuel (initState1 s0 code.baseAddr x) = .returned sFinal ∧
      returnUInt64 sFinal = spec x

/--
  A binary `(UInt64, UInt64) -> UInt64` compiled function `code` satisfies `spec` iff
  for every arbitrary initial CPU state `s0` and all 64-bit inputs `x`, `y`,
  executing `code` terminates cleanly via `RET` and returns `spec x y` in `X0`.
-/
def SatisfiesBinaryUInt64 (code : MachineCode) (fuel : Nat) (spec : BitVec 64 → BitVec 64 → BitVec 64) : Prop :=
  ∀ (s0 : CPUState) (x y : BitVec 64),
    ∃ sFinal,
      executeProgram code fuel (initState2 s0 code.baseAddr x y) = .returned sFinal ∧
      returnUInt64 sFinal = spec x y

/--
  A unary `UInt64 -> Bool` compiled function `code` satisfies `spec` iff
  for every arbitrary initial CPU state `s0` and every 64-bit input `x`,
  executing `code` terminates cleanly via `RET` and returns `spec x` in `W0`
  (with `X0` strictly `0` or `1`).
-/
def SatisfiesUnaryBool (code : MachineCode) (fuel : Nat) (spec : BitVec 64 → Bool) : Prop :=
  ∀ (s0 : CPUState) (x : BitVec 64),
    ∃ sFinal,
      executeProgram code fuel (initState1 s0 code.baseAddr x) = .returned sFinal ∧
      returnBool sFinal = spec x ∧
      (returnUInt64 sFinal = if spec x then 1#64 else 0#64)

/--
  Concrete counterexample refutation for a unary `UInt64 -> UInt64` function:
  exhibits a concrete input `x` where executing `code` returns a value ≠ `spec x`.
-/
def RefutesUnaryUInt64 (code : MachineCode) (fuel : Nat) (spec : BitVec 64 → BitVec 64) (x : BitVec 64) : Prop :=
  ∀ (s0 : CPUState),
    ∃ sFinal,
      executeProgram code fuel (initState1 s0 code.baseAddr x) = .returned sFinal ∧
      returnUInt64 sFinal ≠ spec x

end SwiftVerify
