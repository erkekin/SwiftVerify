/-
  Extracted ARM64 Machine Code from Compiled Swift Fixtures
  Source binary: Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture
  Buggy binary:  Fixtures/SwiftFunctions/.build/release/SwiftFunctionsBuggyFixture
  Extracted via: swift-verify extract (raw 32-bit little-endian ARM64 words)
-/
import SwiftVerify.Execute

namespace Generated

/-- `_$s17SwiftFunctionsLib6doubleys6UInt64VADF` @ 0x100001bac -/
def doubleCode : SwiftVerify.MachineCode :=
  { baseAddr := 0x100001bac#64
    words := [0xd37ff800#32, 0xd65f03c0#32] }

/-- `_$s17SwiftFunctionsLib3addys6UInt64VAD_ADtF` @ 0x100001bb4 -/
def addCode : SwiftVerify.MachineCode :=
  { baseAddr := 0x100001bb4#64
    words := [0x8b000020#32, 0xd65f03c0#32] }

/-- `_$s17SwiftFunctionsLib9incrementys6UInt64VADF` @ 0x100001bbc -/
def incrementCode : SwiftVerify.MachineCode :=
  { baseAddr := 0x100001bbc#64
    words := [0x91000400#32, 0xd65f03c0#32] }

/-- `_$s17SwiftFunctionsLib7maximumys6UInt64VAD_ADtF` @ 0x100001bc4 -/
def maximumCode : SwiftVerify.MachineCode :=
  { baseAddr := 0x100001bc4#64
    words := [0xeb00003f#32, 0x9a808020#32, 0xd65f03c0#32] }

/-- `_$s17SwiftFunctionsLib6isEvenySbs6UInt64VF` @ 0x100001bd0 -/
def isEvenCode : SwiftVerify.MachineCode :=
  { baseAddr := 0x100001bd0#64
    words := [0xf240001f#32, 0x1a9f17e0#32, 0xd65f03c0#32] }

/-- Buggy `_$s26SwiftFunctionsBuggyFixture6doubleys6UInt64VADF` (`x &* 3`) @ 0x100000bf0 -/
def doubleBuggyCode : SwiftVerify.MachineCode :=
  { baseAddr := 0x100000bf0#64
    words := [0x8b000400#32, 0xd65f03c0#32] }

end Generated
