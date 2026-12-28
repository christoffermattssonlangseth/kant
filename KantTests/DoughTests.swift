import XCTest
@testable import Kant

final class DoughTests: XCTestCase {
    /// Matches the web calculator: 6 × 16" regular → 480 g balls, 1705 g flour, 1057 g water.
    func testMatchesWebCalculatorAt16Inch() {
        let r = DoughCalculator.calculate(DoughSettings(diameterCm: 40.64, yeast: .activeDry))
        XCTAssertEqual(r.ballWeight, 480, accuracy: 1)
        XCTAssertEqual(r.flour, 1705, accuracy: 3)
        XCTAssertEqual(r.water, 1057, accuracy: 2)
        XCTAssertEqual(r.hydration, 62)
    }

    func testGlutenFree() {
        var s = DoughSettings(); s.glutenFree = true
        let r = DoughCalculator.calculate(s)
        XCTAssertEqual(r.hydration, 80)
        XCTAssertTrue(r.ingredients.contains { $0.name == "Psyllium husk" })
    }

    func testFreshYeastConversion() {
        var s = DoughSettings(); s.yeast = .fresh
        let y = DoughCalculator.calculate(s).ingredients.first { $0.name == "Yeast" }!
        XCTAssertEqual(y.bakersPercent, 1.0, accuracy: 0.0001)
    }
}

final class ContainerTipTests: XCTestCase {
    func testRegular40cmNeedsOneAndAQuarterLitre() {
        // 465 g ball → ~443 ml → ×2.5 ≈ 1.11 L → rounded up to 1.25 L
        let tip = DoughCalculator.containerTip(DoughSettings(diameterCm: 40))
        XCTAssertEqual(tip.litresPerBall, 1.25)
        XCTAssertEqual(tip.boxSpacingCm, 15)
    }

    func testThirtyCmNeedsThreeQuarterLitreTub() {
        // ~262 g ball → ~250 ml → ×2.5 ≈ 0.62 L → 0.75 L (home fridges run warmer than a pizzeria's)
        let tip = DoughCalculator.containerTip(DoughSettings(diameterCm: 30))
        XCTAssertEqual(tip.litresPerBall, 0.75)
    }
}

final class StepTimerTests: XCTestCase {
    func testRegularMethodHasTimersOnTimedSteps() {
        let steps = DoughCalculator.instructions(DoughSettings())
        XCTAssertEqual(steps.compactMap(\.timer).map(\.label), ["2 min", "10 min", "1–3 h", "2–4 days", "4–5 h", "5 min"])
        XCTAssertEqual(steps.filter(\.isFermentation).count, 1)
    }

    func testRunningTimerProgress() {
        let start = Date(timeIntervalSince1970: 0)
        let t = RunningTimer(stepID: "x", stepText: "x", start: start,
                             readyAt: start.addingTimeInterval(100), latestAt: start.addingTimeInterval(200))
        XCTAssertEqual(t.progress(at: start.addingTimeInterval(50)), 0.5)
        XCTAssertTrue(t.isReady(at: start.addingTimeInterval(150)))
        XCTAssertFalse(t.isPastLatest(at: start.addingTimeInterval(150)))
        XCTAssertTrue(t.isPastLatest(at: start.addingTimeInterval(201)))
    }
}

final class TubFitTests: XCTestCase {
    func testThreeQuarterLitreTubTopsOutAt32cmRegular() {
        // 0.75 L × 1.05 g/ml ÷ 2.5 = 315 g
        XCTAssertEqual(DoughCalculator.maxDiameter(DoughSettings(), tubLitres: 0.75), 32)
        XCTAssertTrue(DoughCalculator.fits(DoughSettings(diameterCm: 32), tubLitres: 0.75))
        XCTAssertFalse(DoughCalculator.fits(DoughSettings(diameterCm: 36), tubLitres: 0.75), "the 377 g balls that outgrew the tubs")
        XCTAssertTrue(DoughCalculator.fits(DoughSettings(diameterCm: 36), tubLitres: 1.0))
    }

    func testLessYeastNeedsLessHeadroom() {
        XCTAssertEqual(DoughCalculator.tubGrowth(DoughSettings()), 2.5, accuracy: 0.0001)
        XCTAssertEqual(DoughCalculator.tubGrowth(DoughSettings(yeastScale: 0.7)), 2.05, accuracy: 0.0001)
        // At 70 % yeast the 36 cm balls fit 0.75 L tubs again.
        XCTAssertTrue(DoughCalculator.fits(DoughSettings(diameterCm: 36, yeastScale: 0.7), tubLitres: 0.75))
        XCTAssertEqual(DoughCalculator.containerTip(DoughSettings(diameterCm: 36, yeastScale: 0.7)).litresPerBall, 0.75)
    }

    func testPercentFormatting() {
        XCTAssertEqual(DoughCalculator.fmtPct(62), "62 %")
        let sep = Locale.current.decimalSeparator ?? "."
        XCTAssertEqual(DoughCalculator.fmtPct(62.5), "62\(sep)5 %")
        XCTAssertEqual(DoughCalculator.fmtPct(0.4), "0\(sep)4 %")
    }

    func testRoomTemperatureRestSuggestsATrayWhenTubsAreTight() {
        let steps = DoughCalculator.instructions(DoughSettings())
        let fridge = steps.firstIndex(where: \.isFermentation)!
        XCTAssertEqual(steps[fridge + 1].note, DoughCalculator.roomRestNote)
        XCTAssertEqual(steps.filter { $0.note != nil }.count, 1)
        XCTAssertTrue(DoughCalculator.recipeText(DoughSettings()).contains("Tubs tight?"))
        var gf = DoughSettings(); gf.glutenFree = true
        XCTAssertTrue(DoughCalculator.instructions(gf).allSatisfy { $0.note == nil })
    }

    func testYeastAmountScalesOnlyTheYeast() {
        let normal = DoughCalculator.calculate(DoughSettings())
        let less = DoughCalculator.calculate(DoughSettings(yeastScale: 0.7))
        let yeast = { (r: DoughResult) in r.ingredients.first { $0.name == "Yeast" }!.bakersPercent }
        XCTAssertEqual(yeast(normal), 1.0, accuracy: 0.0001)  // fresh: 0.4 % active dry × 2.5
        XCTAssertEqual(yeast(less), 0.7, accuracy: 0.0001)
        XCTAssertEqual(less.hydration, normal.hydration)
        XCTAssertEqual(less.ballWeight, normal.ballWeight)
        // Out-of-range values are clamped, and old saved settings without the field decode to the recipe's amount.
        XCTAssertEqual(yeast(DoughCalculator.calculate(DoughSettings(yeastScale: 0.1))), 0.4, accuracy: 0.0001)
        let old = try! JSONDecoder().decode(DoughSettings.self, from: Data(#"{"diameterCm":36}"#.utf8))
        XCTAssertNil(old.yeastScale)
    }
}
