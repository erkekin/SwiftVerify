/-
  SwiftVerify — Trusted Computing Base: ARM64 Instruction Decoder

  Decodes raw 32-bit little-endian ARM64 machine-code words (`BitVec 32`)
  directly into a structured `Instruction` AST.

  Invariant: Any unmodeled or reserved encoding MUST return `DecodeResult.unsupported`.
  Unknown instructions are NEVER silently ignored or treated as no-ops.
-/
import SwiftVerify.CPU

namespace SwiftVerify

/-- Shift type for shifted-register instructions. -/
inductive ShiftType where
  | lsl
  | lsr
  | asr
  | ror
  deriving DecidableEq, Repr

/-- Logical operation kind. -/
inductive LogicalOp where
  | and
  | orr
  | eor
  | ands
  deriving DecidableEq, Repr

/-- Conditional select variant. -/
inductive CondSelectOp where
  | csel
  | csinc
  | csinv
  | csneg
  deriving DecidableEq, Repr

/-- ARM64 4-bit condition code (`cond[3:0]`). -/
abbrev CondCode := BitVec 4

/-- Decoded ARM64 instruction AST (explicitly scoped to verified ISA subset). -/
inductive Instruction where
  /-- `ADD`/`ADDS`/`SUB`/`SUBS` (immediate). -/
  | addSubImm (is64 : Bool) (isSub : Bool) (setFlags : Bool)
      (rd : Reg) (rn : Reg) (imm : BitVec 64)
  /-- `ADD`/`ADDS`/`SUB`/`SUBS` (shifted register), includes `CMP` alias. -/
  | addSubReg (is64 : Bool) (isSub : Bool) (setFlags : Bool)
      (shift : ShiftType) (amount : Nat) (rd : Reg) (rn : Reg) (rm : Reg)
  /-- `UBFM` (unsigned bitfield move), includes `LSL`/`LSR` immediate aliases. -/
  | ubfm (is64 : Bool) (rd : Reg) (rn : Reg) (immr : Nat) (imms : Nat)
  /-- `AND`/`ORR`/`EOR`/`ANDS` (immediate), includes `TST` immediate alias. -/
  | logicalImm (is64 : Bool) (op : LogicalOp) (rd : Reg) (rn : Reg) (imm : BitVec 64)
  /-- `AND`/`ORR`/`EOR`/`ANDS` (shifted register), includes `MOV` register alias. -/
  | logicalReg (is64 : Bool) (op : LogicalOp) (invertRm : Bool)
      (shift : ShiftType) (amount : Nat) (rd : Reg) (rn : Reg) (rm : Reg)
  /-- `CSEL`/`CSINC`/`CSINV`/`CSNEG`, includes `CSET` alias. -/
  | condSelect (is64 : Bool) (op : CondSelectOp) (cond : CondCode)
      (rd : Reg) (rn : Reg) (rm : Reg)
  /-- `MOVZ` (move wide with zero). -/
  | movz (is64 : Bool) (rd : Reg) (imm16 : BitVec 16) (shiftBits : Nat)
  /-- `RET {Xn}` (return from subroutine). -/
  | ret (rn : Reg)
  deriving DecidableEq, Repr

/-- Explicit decode outcome; unsupported encodings are first-class errors. -/
inductive DecodeResult where
  | ok (inst : Instruction)
  | unsupported (word : BitVec 32) (reason : String)
  deriving DecidableEq, Repr

/-- Extract bits `[hi:lo]` from a 32-bit instruction word as a `Nat`. -/
@[inline, simp]
def extractBits (w : BitVec 32) (hi lo : Nat) : Nat :=
  (w.toNat >>> lo) % (1 <<< (hi - lo + 1))

/-- Extract a single bit at index `idx` from a 32-bit word. -/
@[inline, simp]
def extractBit (w : BitVec 32) (idx : Nat) : Bool :=
  ((w.toNat >>> idx) &&& 1) == 1

/-- Extract a 5-bit register field `[lo+4 : lo]`. -/
@[inline, simp]
def extractReg (w : BitVec 32) (lo : Nat) : Reg :=
  ⟨(w.toNat >>> lo) % 32, Nat.mod_lt _ (by decide)⟩

/-- Helper: right-rotate an `esize`-bit pattern `val` by `r` bits. -/
def rorNat (val : Nat) (esize : Nat) (r : Nat) : Nat :=
  let r' := r % esize
  if r' == 0 then val
  else
    let mask := (1 <<< esize) - 1
    let lo := val &&& ((1 <<< r') - 1)
    ((val >>> r') ||| (lo <<< (esize - r'))) &&& mask

/-- Replicate an `esize`-bit pattern across 64 bits. -/
def replicatePattern (elem : Nat) (esize : Nat) : Nat :=
  let count := 64 / esize
  let rec go (i : Nat) (acc : Nat) : Nat :=
    match i with
    | 0 => acc
    | n + 1 => go n ((acc <<< esize) ||| elem)
  go count 0

/--
  ARMv8-A `DecodeBitMasks(immN, imms, immr)` for logical immediate instructions.
  Returns `none` for reserved encodings (which the decoder reports as `.unsupported`).
-/
def decodeLogicalImmediate (is64 : Bool) (immN : Bool) (imms : Nat) (immr : Nat) : Option (BitVec 64) :=
  -- Determine highest set bit of (immN : ~imms[5:0])
  let notImms := (63 - (imms % 64))
  let lenOpt : Option Nat :=
    if immN then some 6
    else if (notImms &&& 32) != 0 then some 5
    else if (notImms &&& 16) != 0 then some 4
    else if (notImms &&& 8) != 0 then some 3
    else if (notImms &&& 4) != 0 then some 2
    else if (notImms &&& 2) != 0 then some 1
    else none
  match lenOpt with
  | none => none
  | some len =>
    if !is64 && len == 6 then none
    else
      let esize := 1 <<< len
      let levels := esize - 1
      let s := imms &&& levels
      let r := immr &&& levels
      if s == levels then none  -- all-ones pattern is reserved in ARM64
      else
        let welem := (1 <<< (s + 1)) - 1
        let rotated := rorNat welem esize r
        let full := replicatePattern rotated esize
        if is64 then
          some (BitVec.ofNat 64 full)
        else
          some (BitVec.ofNat 64 (full &&& 0xFFFFFFFF))

/-- Decode a 32-bit ARM64 instruction word. -/
def decode (w : BitVec 32) : DecodeResult :=
  -- 1. RET: bits [31:10] == 0b1101011001011111000000 (0x3597C0), bits [4:0] == 0
  if extractBits w 31 10 == 0x3597C0 && extractBits w 4 0 == 0 then
    .ok (.ret (extractReg w 5))

  -- 2. ADD / ADDS / SUB / SUBS (immediate): bits [28:24] == 0b10001 (0x11)
  else if extractBits w 28 24 == 0x11 then
    if extractBit w 23 then
      .unsupported w "ADD/SUB immediate with reserved bit[23]=1"
    else
      let is64 := extractBit w 31
      let isSub := extractBit w 30
      let setFlags := extractBit w 29
      let sh := extractBit w 22
      let imm12 := extractBits w 21 10
      let immVal := if sh then imm12 <<< 12 else imm12
      let rn := extractReg w 5
      let rd := extractReg w 0
      .ok (.addSubImm is64 isSub setFlags rd rn (BitVec.ofNat 64 immVal))

  -- 3. ADD / ADDS / SUB / SUBS (shifted register): bits [28:24] == 0b01011 (0x0B), bit [21] == 0
  else if extractBits w 28 24 == 0x0B && !extractBit w 21 then
    let is64 := extractBit w 31
    let isSub := extractBit w 30
    let setFlags := extractBit w 29
    let shiftBits := extractBits w 23 22
    let imm6 := extractBits w 15 10
    if !is64 && imm6 >= 32 then
      .unsupported w "32-bit ADD/SUB shifted register with shift >= 32"
    else
      match shiftBits with
      | 0 => .ok (.addSubReg is64 isSub setFlags .lsl imm6 (extractReg w 0) (extractReg w 5) (extractReg w 16))
      | 1 => .ok (.addSubReg is64 isSub setFlags .lsr imm6 (extractReg w 0) (extractReg w 5) (extractReg w 16))
      | 2 => .ok (.addSubReg is64 isSub setFlags .asr imm6 (extractReg w 0) (extractReg w 5) (extractReg w 16))
      | _ => .unsupported w "ADD/SUB shifted register with reserved shift=11"

  -- 4. UBFM (unsigned bitfield move, includes LSL/LSR immediate): bits [30:23] == 0b10100110 (0xA6)
  else if extractBits w 30 23 == 0xA6 then
    let is64 := extractBit w 31
    let nBit := extractBit w 22
    let immr := extractBits w 21 16
    let imms := extractBits w 15 10
    if is64 != nBit then
      .unsupported w "UBFM with N != sf"
    else if !is64 && (immr >= 32 || imms >= 32) then
      .unsupported w "32-bit UBFM with immr/imms >= 32"
    else
      .ok (.ubfm is64 (extractReg w 0) (extractReg w 5) immr imms)

  -- 5. Logical (immediate): bits [28:23] == 0b100100 (0x24)
  else if extractBits w 28 23 == 0x24 then
    let is64 := extractBit w 31
    let opc := extractBits w 30 29
    let immN := extractBit w 22
    let immr := extractBits w 21 16
    let imms := extractBits w 15 10
    match decodeLogicalImmediate is64 immN imms immr with
    | none => .unsupported w "Logical immediate with reserved bitmask encoding"
    | some imm =>
      let op := match opc with
        | 0 => LogicalOp.and
        | 1 => LogicalOp.orr
        | 2 => LogicalOp.eor
        | _ => LogicalOp.ands
      .ok (.logicalImm is64 op (extractReg w 0) (extractReg w 5) imm)

  -- 6. Logical (shifted register): bits [28:24] == 0b01010 (0x0A)
  else if extractBits w 28 24 == 0x0A then
    let is64 := extractBit w 31
    let opc := extractBits w 30 29
    let shiftBits := extractBits w 23 22
    let invertRm := extractBit w 21
    let imm6 := extractBits w 15 10
    if !is64 && imm6 >= 32 then
      .unsupported w "32-bit logical shifted register with shift >= 32"
    else
      let op := match opc with
        | 0 => LogicalOp.and
        | 1 => LogicalOp.orr
        | 2 => LogicalOp.eor
        | _ => LogicalOp.ands
      let sh := match shiftBits with
        | 0 => ShiftType.lsl
        | 1 => ShiftType.lsr
        | 2 => ShiftType.asr
        | _ => ShiftType.ror
      .ok (.logicalReg is64 op invertRm sh imm6 (extractReg w 0) (extractReg w 5) (extractReg w 16))

  -- 7. Conditional select (CSEL, CSINC, CSINV, CSNEG): bits [28:21] == 0b11010100 (0xD4), bit [29] == 0, bit [11] == 0
  else if extractBits w 28 21 == 0xD4 && !extractBit w 29 && !extractBit w 11 then
    let is64 := extractBit w 31
    let opBit := extractBit w 30
    let op2Bit := extractBit w 10
    let cond : CondCode := BitVec.ofNat 4 (extractBits w 15 12)
    let csOp : CondSelectOp := match opBit, op2Bit with
      | false, false => .csel
      | false, true  => .csinc
      | true,  false => .csinv
      | true,  true  => .csneg
    .ok (.condSelect is64 csOp cond (extractReg w 0) (extractReg w 5) (extractReg w 16))

  -- 8. MOVZ (move wide with zero): bits [30:23] == 0b10100101 (0xA5)
  else if extractBits w 30 23 == 0xA5 then
    let is64 := extractBit w 31
    let hw := extractBits w 22 21
    if !is64 && hw >= 2 then
      .unsupported w "32-bit MOVZ with hw >= 2"
    else
      let imm16 : BitVec 16 := BitVec.ofNat 16 (extractBits w 20 5)
      .ok (.movz is64 (extractReg w 0) imm16 (hw * 16))

  else
    .unsupported w "Unmodeled ARM64 instruction encoding"

end SwiftVerify
