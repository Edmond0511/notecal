import Foundation
import Testing
@testable import NoteCalCore

private func loadCases() throws -> [[String: Any]] {
    let url = try #require(Bundle.module.url(forResource: "format", withExtension: "json", subdirectory: "Fixtures"))
    return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
}

private func run(_ fn: String, _ args: [Any]) -> Any? {
    let num = { (i: Int) in (args[i] as! NSNumber).doubleValue }
    let str = { (i: Int) in args[i] as! String }
    let qty = { QuantityUnits.QuantityUnit(rawValue: str(1))! }
    let water = { WaterUnits.WaterUnit(rawValue: str(1))! }
    switch fn {
    case "truncateNumber":
        return args.count > 1 ? NumberFormat.truncateNumber(num(0), maxDigits: Int(num(1))) : NumberFormat.truncateNumber(num(0))
    case "formatWater":
        let w = NumberFormat.formatWater(num(0))
        return ["value": w.value, "unit": w.unit.rawValue]
    case "normalizeUnit": return QuantityUnits.normalizeUnit(str(0))?.rawValue
    case "toGrams": return QuantityUnits.toGrams(num(0), qty())
    case "fromGrams": return QuantityUnits.fromGrams(num(0), qty())
    case "formatQtyValue": return QuantityUnits.formatQtyValue(num(0))
    case "normalizeWaterUnit": return WaterUnits.normalizeWaterUnit(str(0))?.rawValue
    case "toMl": return WaterUnits.toMl(num(0), water())
    case "fromMl": return WaterUnits.fromMl(num(0), water())
    case "formatInUnit": return WaterUnits.formatInUnit(num(0), water())
    default: Issue.record("unknown fn \(fn)"); return nil
    }
}

private func matches(_ actual: Any?, _ expected: Any) -> Bool {
    switch expected {
    case is NSNull: return actual == nil
    case let e as String: return actual as? String == e
    case let e as [String: String]: return actual as? [String: String] == e
    case let e as NSNumber:
        guard let a = actual as? Double else { return false }
        return a == e.doubleValue || abs(a - e.doubleValue) <= 1e-9 * abs(e.doubleValue)
    default: return false
    }
}

@Suite struct FormatTests {
    @Test func everyFixtureCaseMatchesRN() throws {
        let cases = try loadCases()
        #expect(cases.count == 145)
        for c in cases {
            let fn = c["fn"] as! String, args = c["args"] as! [Any], out = c["out"]!
            let actual = run(fn, args)
            #expect(matches(actual, out), "\(fn)(\(args)) = \(String(describing: actual)), expected \(out)")
        }
    }

    @Test func jsRoundTiesTowardPositiveInfinity() {
        #expect(NumberFormat.jsRound(2.5) == 3)
        #expect(NumberFormat.jsRound(-2.5) == -2)
        #expect(NumberFormat.jsRound(-2.6) == -3)
    }

    @Test func toFixedRoundsExactTiesAwayFromZeroLikeJS() {
        #expect(NumberFormat.toFixed(2.5, 0) == "3")
        #expect(NumberFormat.toFixed(0.125, 2) == "0.13")
        #expect(NumberFormat.toFixed(-0.125, 2) == "-0.13")
        #expect(NumberFormat.toFixed(1.005, 2) == "1.00")
        #expect(NumberFormat.toFixed(12.34, 1) == "12.3")
    }

    @Test(arguments: [
        (1.0, "1"), (-0.5, "-0.5"), (100.0, "100"), (0.1, "0.1"), (1e-7, "1e-7"), (0.000001, "0.000001"),
        (1e16, "10000000000000000"), (1.5e21, "1.5e+21"), (123.456, "123.456"), (-0.0, "0"),
    ])
    func jsStringMatchesNumberToString(_ x: Double, _ expected: String) {
        #expect(NumberFormat.jsString(x) == expected)
    }

    @Test func waterPresetsMirrorRN() {
        #expect(WaterUnits.presets.map(\.id) == ["glass", "cup", "mug", "bottle", "sports", "bigBottle"])
        #expect(WaterUnits.presets.last == .init(id: "bigBottle", label: "Big Bottle", amountMl: 1000, displayValue: 1, displayUnit: .L))
        #expect(QuantityUnits.weightUnits == [.servings, .g, .oz, .lbs])
    }
}
