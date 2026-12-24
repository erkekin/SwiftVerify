/-
  SwiftVerify — Trusted Computing Base: ARM64 CPU State Model
  Model version: swiftverify-arm64-v0.1

  Models 64-bit general-purpose registers (X0..X30), 32-bit aliases (W0..W30),
  the zero register (XZR/WZR, index 31), stack pointer (SP), program counter (PC),
  NZCV condition flags, and function return status.
-/

namespace SwiftVerify

/-- 5-bit register index (0..30 = X0..X30, 31 = XZR/SP depending on instruction). -/
abbrev Reg := Fin 32

/-- ARM64 NZCV processor condition flags. -/
structure Flags where
  n : Bool := false  -- Negative
  z : Bool := false  -- Zero
  c : Bool := false  -- Carry (unsigned overflow / no-borrow)
  v : Bool := false  -- Overflow (signed overflow)
  deriving DecidableEq, Repr

/-- ARM64 architectural CPU state for pure register-level leaf functions. -/
structure CPUState where
  regs     : Fin 31 → BitVec 64
  sp       : BitVec 64
  pc       : BitVec 64
  flags    : Flags
  returned : Bool := false

namespace CPUState

/-- Read a 64-bit general-purpose register; index 31 reads as XZR (0). -/
@[simp]
def readReg (s : CPUState) (r : Reg) : BitVec 64 :=
  if h : r.val < 31 then
    s.regs ⟨r.val, h⟩
  else
    0#64

/-- Write a 64-bit general-purpose register; writes to index 31 (XZR) are discarded. -/
@[simp]
def writeReg (s : CPUState) (r : Reg) (v : BitVec 64) : CPUState :=
  if h : r.val < 31 then
    { s with regs := fun i => if i = ⟨r.val, h⟩ then v else s.regs i }
  else
    s

/-- Read a 64-bit register where index 31 refers to SP (used by ADD/SUB immediate). -/
@[simp]
def readRegOrSP (s : CPUState) (r : Reg) : BitVec 64 :=
  if h : r.val < 31 then
    s.regs ⟨r.val, h⟩
  else
    s.sp

/-- Write a 64-bit register where index 31 refers to SP. -/
@[simp]
def writeRegOrSP (s : CPUState) (r : Reg) (v : BitVec 64) : CPUState :=
  if h : r.val < 31 then
    { s with regs := fun i => if i = ⟨r.val, h⟩ then v else s.regs i }
  else
    { s with sp := v }

/-- Read a 32-bit register alias (W0..W30, WZR). -/
@[simp]
def readReg32 (s : CPUState) (r : Reg) : BitVec 32 :=
  (s.readReg r).truncate 32

/-- Write a 32-bit register alias (W0..W30, WZR), zero-extending to 64 bits per ARMv8-A. -/
@[simp]
def writeReg32 (s : CPUState) (r : Reg) (v : BitVec 32) : CPUState :=
  s.writeReg r (v.zeroExtend 64)

/-- Advance the program counter by 4 bytes (one ARM64 instruction). -/
@[simp]
def advancePC (s : CPUState) : CPUState :=
  { s with pc := s.pc + 4#64 }

@[simp]
theorem writeReg_pc (s : CPUState) (r : Reg) (v : BitVec 64) :
    (s.writeReg r v).pc = s.pc := by
  unfold writeReg; split <;> rfl

@[simp]
theorem writeReg_returned (s : CPUState) (r : Reg) (v : BitVec 64) :
    (s.writeReg r v).returned = s.returned := by
  unfold writeReg; split <;> rfl

@[simp]
theorem writeReg_xzr (s : CPUState) (v : BitVec 64) :
    s.writeReg 31 v = s := by
  rfl

@[simp]
theorem readReg_xzr (s : CPUState) :
    s.readReg 31 = 0#64 := by
  rfl

@[simp] theorem reg_val_0 : (0 : Reg).val = 0 := rfl
@[simp] theorem reg_val_1 : (1 : Reg).val = 1 := rfl
@[simp] theorem reg_val_30 : (30 : Reg).val = 30 := rfl
@[simp] theorem reg_val_31 : (31 : Reg).val = 31 := rfl

end CPUState

end SwiftVerify
