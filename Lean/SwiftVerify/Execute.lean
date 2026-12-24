/-
  SwiftVerify — Trusted Computing Base: ARM64 Operational Semantics

  Defines instruction execution (`execInstruction`), single-step execution (`step`),
  and bounded multi-step function execution (`executeProgram`) over raw machine-code
  word sequences.

  Any decode failure, out-of-bounds PC, or step exhaustion returns an explicit
  error variant (`ExecOutcome.unsupported`, `ExecOutcome.fault`, `ExecOutcome.timeout`).
-/
import SwiftVerify.CPU
import SwiftVerify.Decode

namespace SwiftVerify

/-- Evaluate an ARM64 4-bit condition code against NZCV flags (ARMv8-A `ConditionHolds`). -/
@[simp]
def conditionHolds (cond : CondCode) (f : Flags) : Bool :=
  let base := match cond.toNat >>> 1 with
    | 0 => f.z                          -- EQ (0000) / NE (0001)
    | 1 => f.c                          -- CS/HS (0010) / CC/LO (0011)
    | 2 => f.n                          -- MI (0100) / PL (0101)
    | 3 => f.v                          -- VS (0110) / VC (0111)
    | 4 => f.c && !f.z                  -- HI (1000) / LS (1001)
    | 5 => f.n == f.v                   -- GE (1010) / LT (1011)
    | 6 => (f.n == f.v) && !f.z         -- GT (1100) / LE (1101)
    | _ => true                         -- AL (1110) / NV (1111)
  if (cond.toNat &&& 1) == 1 && cond.toNat != 15 then !base else base

/-- Apply a shift to a 64-bit value. -/
@[simp]
def applyShift64 (v : BitVec 64) (sh : ShiftType) (amt : Nat) : BitVec 64 :=
  match sh with
  | .lsl => v <<< amt
  | .lsr => v >>> amt
  | .asr => BitVec.sshiftRight v amt
  | .ror => BitVec.rotateRight v amt

/-- Apply a shift to a 32-bit value. -/
@[simp]
def applyShift32 (v : BitVec 32) (sh : ShiftType) (amt : Nat) : BitVec 32 :=
  match sh with
  | .lsl => v <<< amt
  | .lsr => v >>> amt
  | .asr => BitVec.sshiftRight v amt
  | .ror => BitVec.rotateRight v amt

/-- Compute ARM64 `AddWithCarry` result and NZCV flags for arbitrary bit-width `w`. -/
@[simp]
def addWithCarry {w : Nat} (x y : BitVec w) (carryIn : Bool) : BitVec w × Flags :=
  let cin : Nat := if carryIn then 1 else 0
  let unsignedSum : Nat := x.toNat + y.toNat + cin
  let res : BitVec w := BitVec.ofNat w unsignedSum
  let nFlag : Bool := res.msb
  let zFlag : Bool := res == 0#w
  let cFlag : Bool := unsignedSum >= (1 <<< w)
  let signedSum : Int := x.toInt + y.toInt + Int.ofNat cin
  let vFlag : Bool := signedSum != res.toInt
  (res, { n := nFlag, z := zFlag, c := cFlag, v := vFlag })

/-- Execute `UBFM` on a `w`-bit value (ARMv8-A `UBFM` semantics). -/
@[simp]
def execUbfmVal {w : Nat} (src : BitVec w) (immr imms : Nat) : BitVec w :=
  if imms >= immr then
    let width := imms - immr + 1
    let mask : BitVec w := BitVec.ofNat w ((1 <<< width) - 1)
    (src >>> immr) &&& mask
  else
    let width := imms + 1
    let mask : BitVec w := BitVec.ofNat w ((1 <<< width) - 1)
    (src &&& mask) <<< (w - immr)

/-- Execute a single decoded ARM64 instruction on `CPUState`. -/
@[simp]
def execInstruction (inst : Instruction) (s : CPUState) : CPUState :=
  match inst with
  | .addSubImm is64 isSub setFlags rd rn imm =>
    if is64 then
      let lhs := s.readRegOrSP rn
      let rhs := if isSub then ~~~imm else imm
      let (res, fl) := addWithCarry lhs rhs isSub
      let s1 := if setFlags then { s with flags := fl } else s
      let s2 := if setFlags then s1.writeReg rd res else s1.writeRegOrSP rd res
      s2.advancePC
    else
      let lhs := (s.readRegOrSP rn).truncate 32
      let imm32 := imm.truncate 32
      let rhs := if isSub then ~~~imm32 else imm32
      let (res, fl) := addWithCarry lhs rhs isSub
      let s1 := if setFlags then { s with flags := fl } else s
      let s2 := if setFlags then s1.writeReg32 rd res else s1.writeRegOrSP rd (res.zeroExtend 64)
      s2.advancePC

  | .addSubReg is64 isSub setFlags sh amt rd rn rm =>
    if is64 then
      let lhs := s.readReg rn
      let op2 := applyShift64 (s.readReg rm) sh amt
      let rhs := if isSub then ~~~op2 else op2
      let (res, fl) := addWithCarry lhs rhs isSub
      let s1 := if setFlags then { s with flags := fl } else s
      (s1.writeReg rd res).advancePC
    else
      let lhs := s.readReg32 rn
      let op2 := applyShift32 (s.readReg32 rm) sh amt
      let rhs := if isSub then ~~~op2 else op2
      let (res, fl) := addWithCarry lhs rhs isSub
      let s1 := if setFlags then { s with flags := fl } else s
      (s1.writeReg32 rd res).advancePC

  | .ubfm is64 rd rn immr imms =>
    if is64 then
      let res := execUbfmVal (s.readReg rn) immr imms
      (s.writeReg rd res).advancePC
    else
      let res := execUbfmVal (s.readReg32 rn) immr imms
      (s.writeReg32 rd res).advancePC

  | .logicalImm is64 op rd rn imm =>
    if is64 then
      let lhs := s.readReg rn
      let res := match op with
        | .and | .ands => lhs &&& imm
        | .orr => lhs ||| imm
        | .eor => lhs ^^^ imm
      match op with
      | .ands =>
        let fl : Flags := { n := res.msb, z := res == 0#64, c := false, v := false }
        ({ s with flags := fl }.writeReg rd res).advancePC
      | _ =>
        (s.writeRegOrSP rd res).advancePC
    else
      let lhs := s.readReg32 rn
      let imm32 := imm.truncate 32
      let res := match op with
        | .and | .ands => lhs &&& imm32
        | .orr => lhs ||| imm32
        | .eor => lhs ^^^ imm32
      match op with
      | .ands =>
        let fl : Flags := { n := res.msb, z := res == 0#32, c := false, v := false }
        ({ s with flags := fl }.writeReg32 rd res).advancePC
      | _ =>
        (s.writeRegOrSP rd (res.zeroExtend 64)).advancePC

  | .logicalReg is64 op invertRm sh amt rd rn rm =>
    if is64 then
      let lhs := s.readReg rn
      let shifted := applyShift64 (s.readReg rm) sh amt
      let rhs := if invertRm then ~~~shifted else shifted
      let res := match op with
        | .and | .ands => lhs &&& rhs
        | .orr => lhs ||| rhs
        | .eor => lhs ^^^ rhs
      let s1 := match op with
        | .ands => { s with flags := { n := res.msb, z := res == 0#64, c := false, v := false } }
        | _ => s
      (s1.writeReg rd res).advancePC
    else
      let lhs := s.readReg32 rn
      let shifted := applyShift32 (s.readReg32 rm) sh amt
      let rhs := if invertRm then ~~~shifted else shifted
      let res := match op with
        | .and | .ands => lhs &&& rhs
        | .orr => lhs ||| rhs
        | .eor => lhs ^^^ rhs
      let s1 := match op with
        | .ands => { s with flags := { n := res.msb, z := res == 0#32, c := false, v := false } }
        | _ => s
      (s1.writeReg32 rd res).advancePC

  | .condSelect is64 op cond rd rn rm =>
    if is64 then
      let res :=
        if conditionHolds cond s.flags then
          s.readReg rn
        else
          let m := s.readReg rm
          match op with
          | .csel  => m
          | .csinc => m + 1#64
          | .csinv => ~~~m
          | .csneg => 0#64 - m
      (s.writeReg rd res).advancePC
    else
      let res :=
        if conditionHolds cond s.flags then
          s.readReg32 rn
        else
          let m := s.readReg32 rm
          match op with
          | .csel  => m
          | .csinc => m + 1#32
          | .csinv => ~~~m
          | .csneg => 0#32 - m
      (s.writeReg32 rd res).advancePC

  | .movz is64 rd imm16 shiftBits =>
    if is64 then
      let res := (imm16.zeroExtend 64) <<< shiftBits
      (s.writeReg rd res).advancePC
    else
      let res := (imm16.zeroExtend 32) <<< shiftBits
      (s.writeReg32 rd res).advancePC

  | .ret rn =>
    { s with pc := s.readReg rn, returned := true }

/-- A compiled function's immutable machine code at its Mach-O virtual base address. -/
structure MachineCode where
  baseAddr : BitVec 64
  words    : List (BitVec 32)
  deriving DecidableEq, Repr

/-- Fetch the 32-bit instruction word at `pc` from `code`, checking 4-byte alignment and bounds. -/
@[simp]
def MachineCode.fetch (code : MachineCode) (pc : BitVec 64) : Option (BitVec 32) :=
  if pc.toNat < code.baseAddr.toNat then
    none
  else
    let offset := pc.toNat - code.baseAddr.toNat
    if offset % 4 != 0 then
      none
    else
      code.words[offset / 4]?

/-- Outcome of executing a compiled function under the formal ARM64 model. -/
inductive ExecOutcome where
  | returned (finalState : CPUState)
  | unsupported (pc : BitVec 64) (word : BitVec 32) (reason : String)
  | fault (pc : BitVec 64) (reason : String)
  | timeout (state : CPUState)

/-- Execute `code` from `state` for up to `fuel` steps, stopping cleanly on `RET`. -/
def executeProgram (code : MachineCode) (fuel : Nat) (s : CPUState) : ExecOutcome :=
  if s.returned then
    .returned s
  else
    match fuel with
    | 0 => .timeout s
    | fuel' + 1 =>
      match code.fetch s.pc with
      | none => .fault s.pc "PC out of function bounds or unaligned"
      | some word =>
        match decode word with
        | .unsupported w reason => .unsupported s.pc w reason
        | .ok inst => executeProgram code fuel' (execInstruction inst s)

/-- Single symbolic execution step lemma (avoids unfolding `decode` inside nested matches). -/
theorem executeProgram_step {code : MachineCode} {fuel : Nat} {s : CPUState}
    {w : BitVec 32} {inst : Instruction}
    (hret : s.returned = false)
    (hfetch : code.fetch s.pc = some w)
    (hdec : decode w = .ok inst) :
    executeProgram code (fuel + 1) s = executeProgram code fuel (execInstruction inst s) := by
  conv => lhs; unfold executeProgram
  simp only [hret, hfetch, hdec, Bool.false_eq_true, ↓reduceIte]

/-- Termination lemma when `RET` has set `returned = true`. -/
theorem executeProgram_done {code : MachineCode} {fuel : Nat} {s : CPUState}
    (hret : s.returned = true) :
    executeProgram code fuel s = .returned s := by
  conv => lhs; unfold executeProgram
  simp only [hret, ↓reduceIte]

end SwiftVerify
