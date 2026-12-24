import SwiftFunctionsLib

// Prevent dead-code elimination by calling every fixture function
// with runtime-supplied arguments.
let args = CommandLine.arguments
let a = args.count > 1 ? (UInt64(args[1]) ?? 7) : 7
let b = args.count > 2 ? (UInt64(args[2]) ?? 13) : 13

print("double(\(a)) = \(double(a))")
print("add(\(a), \(b)) = \(add(a, b))")
print("increment(\(a)) = \(increment(a))")
print("maximum(\(a), \(b)) = \(maximum(a, b))")
print("isEven(\(a)) = \(isEven(a))")
