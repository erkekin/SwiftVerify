// Deliberately buggy fixture for negative verification testing.
// `double` computes `x &* 3` instead of `x &* 2`.

@inline(never)
public func double(_ x: UInt64) -> UInt64 {
    x &* 3
}

let args = CommandLine.arguments
let a = args.count > 1 ? (UInt64(args[1]) ?? 7) : 7
print("double(\(a)) = \(double(a))")
