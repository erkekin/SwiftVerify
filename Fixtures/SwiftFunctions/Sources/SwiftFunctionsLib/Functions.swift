// Test fixture functions for SwiftVerify.
// Compiled with optimization (-O) for ARM64.
// @inline(never) preserves standalone function bodies in the Mach-O binary.

@inline(never)
public func double(_ x: UInt64) -> UInt64 {
    x &* 2
}

@inline(never)
public func add(_ x: UInt64, _ y: UInt64) -> UInt64 {
    x &+ y
}

@inline(never)
public func increment(_ x: UInt64) -> UInt64 {
    x &+ 1
}

@inline(never)
public func maximum(_ x: UInt64, _ y: UInt64) -> UInt64 {
    x > y ? x : y
}

@inline(never)
public func isEven(_ x: UInt64) -> Bool {
    x & 1 == 0
}
