# SwiftFunctions Test Fixtures

Compiled with Apple Swift 6.4 (`swift build -c release` / `swiftc -O -target arm64-apple-macosx14.0`).

## Observed ARM64 Machine Code

### `SwiftFunctionsFixture` (Correct Implementations)

| Function | Mangled Symbol | Address | Encoding (32-bit) | Disassembly | Canonical ARM64 Instruction |
|---|---|---|---|---|---|
| `double(_:)` | `_$s17SwiftFunctionsLib6doubleys6UInt64VADF` | `0x100001bac` | `0xd37ff800` | `lsl x0, x0, #1` | `UBFM X0, X0, #63, #62` |
| | | `0x100001bb0` | `0xd65f03c0` | `ret` | `RET X30` |
| `add(_:_:)` | `_$s17SwiftFunctionsLib3addys6UInt64VAD_ADtF` | `0x100001bb4` | `0x8b000020` | `add x0, x1, x0` | `ADD X0, X1, X0, LSL #0` |
| | | `0x100001bb8` | `0xd65f03c0` | `ret` | `RET X30` |
| `increment(_:)` | `_$s17SwiftFunctionsLib9incrementys6UInt64VADF` | `0x100001bbc` | `0x91000400` | `add x0, x0, #0x1` | `ADD X0, X0, #1` |
| | | `0x100001bc0` | `0xd65f03c0` | `ret` | `RET X30` |
| `maximum(_:_:)` | `_$s17SwiftFunctionsLib7maximumys6UInt64VAD_ADtF` | `0x100001bc4` | `0xeb00003f` | `cmp x1, x0` | `SUBS XZR, X1, X0, LSL #0` |
| | | `0x100001bc8` | `0x9a808020` | `csel x0, x1, x0, hi` | `CSEL X0, X1, X0, HI` |
| | | `0x100001bcc` | `0xd65f03c0` | `ret` | `RET X30` |
| `isEven(_:)` | `_$s17SwiftFunctionsLib6isEvenySbs6UInt64VF` | `0x100001bd0` | `0xf240001f` | `tst x0, #0x1` | `ANDS XZR, X0, #0x1` |
| | | `0x100001bd4` | `0x1a9f17e0` | `cset w0, eq` | `CSINC W0, WZR, WZR, NE` |
| | | `0x100001bd8` | `0xd65f03c0` | `ret` | `RET X30` |

### `SwiftFunctionsBuggyFixture` (Negative Test: `x &* 3`)

| Function | Mangled Symbol | Address | Encoding (32-bit) | Disassembly | Canonical ARM64 Instruction |
|---|---|---|---|---|---|
| `double(_:)` | `_$s26SwiftFunctionsBuggyFixture6doubleys6UInt64VADF` | `0x100000bf0` | `0x8b000400` | `add x0, x0, x0, lsl #1` | `ADD X0, X0, X0, LSL #1` |
| | | `0x100000bf4` | `0xd65f03c0` | `ret` | `RET X30` |
