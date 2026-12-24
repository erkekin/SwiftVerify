#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "============================================================"
echo "  SwiftVerify — End-to-End Formal Verification Demo"
echo "============================================================"
echo ""

echo "[1/7] Building SwiftVerify CLI..."
swift build -c release >/dev/null
CLI=".build/release/swift-verify"

echo "[2/7] Compiling optimized ARM64 Swift test fixtures..."
(cd Fixtures/SwiftFunctions && swift build -c release >/dev/null)
FIXTURE="Fixtures/SwiftFunctions/.build/release/SwiftFunctionsFixture"
BUGGY="Fixtures/SwiftFunctions/.build/release/SwiftFunctionsBuggyFixture"

echo "[3/7] Building Lean 4 ARM64 formal semantics & axiom-audited proofs..."
(cd Lean && lake build SwiftVerify Specifications Generated Proofs)

echo ""
echo "[4/7] Inspecting Mach-O fixture & extracting double()..."
"$CLI" inspect "$FIXTURE"
echo ""
"$CLI" extract "$FIXTURE" --function double

echo ""
echo "[5/7] Verifying all 5 compiled Swift functions against independent Lean specs..."
mkdir -p Reports
"$CLI" verify-all "$FIXTURE" \
  --spec-dir Lean/Specifications \
  --report Reports/demo-fixtures-report.json

echo ""
echo "[6/7] Running NEGATIVE test (deliberately buggy double: x &* 3)..."
if "$CLI" verify "$BUGGY" \
  --function double \
  --spec Lean/Specifications/Double.lean \
  --report Reports/demo-buggy-report.json; then
  echo "ERROR: Buggy fixture unexpectedly verified!"
  exit 1
else
  echo "(Buggy fixture cleanly REFUTED as expected.)"
fi

echo ""
echo "[7/7] Building ARM64 iOS IPA (ExampleApp.ipa) & verifying all 5 functions..."
./Fixtures/ExampleApp/build-ipa.sh >/dev/null
"$CLI" inspect Fixtures/ExampleApp/build/ExampleApp.ipa \
  --dsym Fixtures/ExampleApp/build/ExampleApp.dSYM
echo ""
"$CLI" verify-all Fixtures/ExampleApp/build/ExampleApp.ipa \
  --spec-dir Lean/Specifications \
  --dsym Fixtures/ExampleApp/build/ExampleApp.dSYM \
  --report Reports/demo-ios-ipa-report.json

echo ""
echo "============================================================"
echo "  Demo complete! JSON reports written to Reports/:"
echo "    - Reports/demo-fixtures-report.json"
echo "    - Reports/demo-buggy-report.json"
echo "    - Reports/demo-ios-ipa-report.json"
echo "============================================================"
