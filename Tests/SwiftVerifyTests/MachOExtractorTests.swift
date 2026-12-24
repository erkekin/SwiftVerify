import Testing
import Foundation
@testable import MachOReader
@testable import ARM64Extractor
@testable import LeanBridge

@Test func testExtractFixtureFunctions() throws {
    let fixturePath = "Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture"
    guard FileManager.default.fileExists(atPath: fixturePath) else { return }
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

@Test func testDSYMUUIDMismatchRejected() throws {
    let macFixture = "Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture"
    let iosDSYM = "Fixtures/ExampleApp/build/ExampleApp.dSYM"
    guard FileManager.default.fileExists(atPath: macFixture),
          FileManager.default.fileExists(atPath: iosDSYM) else { return }
    #expect(throws: MachOError.self) {
        _ = try MachOParser().parse(path: macFixture, dsymPath: iosDSYM)
    }
}

@Test func testIPAExtractionAndVerification() throws {
    let ipaPath = "Fixtures/ExampleApp/build/ExampleApp.ipa"
    let dsymPath = "Fixtures/ExampleApp/build/ExampleApp.dSYM"
    guard FileManager.default.fileExists(atPath: ipaPath) else { return }

    let ipa = try IPALoader().extract(ipaPath: ipaPath, dsymPath: dsymPath)
    defer { ipa.cleanup() }

    #expect(ipa.bundleIdentifier == "dev.swiftverify.ExampleApp")
    #expect(ipa.executableName == "ExampleApp")

    let binary = try MachOParser().parse(path: ipa.executableURL.path, dsymPath: dsymPath)
    let extracted = try ARM64FunctionExtractor().extractFunction(named: "double", from: binary)
    let report = LeanVerifier().verify(
        binary: binary,
        displayBinaryPath: ipaPath,
        extracted: extracted,
        specPath: "Lean/Specifications/Double.lean"
    )
    #expect(report.status == .verified)
    #expect(!report.axiomsUsed.contains("sorryAx"))
}

@Test func testBuggyFixtureRefuted() throws {
    let buggyPath = "Fixtures/SwiftFunctions/.build/release/SwiftFunctionsBuggyFixture"
    guard FileManager.default.fileExists(atPath: buggyPath) else { return }

    let binary = try MachOParser().parse(path: buggyPath)
    let extracted = try ARM64FunctionExtractor().extractFunction(named: "double", from: binary)
    let report = LeanVerifier().verify(
        binary: binary,
        displayBinaryPath: buggyPath,
        extracted: extracted,
        specPath: "Lean/Specifications/Double.lean"
    )
    #expect(report.status == .refuted)
    #expect(report.counterexample != nil)
}
