import Testing
import Foundation
@testable import MachOReader
@testable import ARM64Extractor

@Test func testExtractFixtureFunctions() throws {
    let fixturePath = "Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture"
    guard FileManager.default.fileExists(atPath: fixturePath) else {
        return
    }
    let binary = try MachOParser().parse(path: fixturePath)
    #expect(binary.architecture == "arm64")
    #expect(binary.textSection != nil)

    let extractor = ARM64FunctionExtractor()

    let doubleFn = try extractor.extractFunction(named: "double", from: binary)
    #expect(doubleFn.words == [0xd37ff800, 0xd65f03c0])

    let addFn = try extractor.extractFunction(named: "add", from: binary)
    #expect(addFn.words == [0x8b000020, 0xd65f03c0])

    let incFn = try extractor.extractFunction(named: "increment", from: binary)
    #expect(incFn.words == [0x91000400, 0xd65f03c0])

    let maxFn = try extractor.extractFunction(named: "maximum", from: binary)
    #expect(maxFn.words == [0xeb00003f, 0x9a808020, 0xd65f03c0])

    let evenFn = try extractor.extractFunction(named: "isEven", from: binary)
    #expect(evenFn.words == [0xf240001f, 0x1a9f17e0, 0xd65f03c0])
}

@Test func testMissingSymbolThrows() throws {
    let fixturePath = "Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture"
    guard FileManager.default.fileExists(atPath: fixturePath) else { return }
    let binary = try MachOParser().parse(path: fixturePath)
    let extractor = ARM64FunctionExtractor()
    #expect(throws: ExtractionError.self) {
        _ = try extractor.extractFunction(named: "nonExistentFunctionXYZ", from: binary)
    }
}
