import XCTest
@testable import Kant

final class OvenRecipeTests: XCTestCase {
    func testSwedishDefaultsFitTheOwnersTub() {
        let settings = DoughSettings()
        XCTAssertEqual(settings.diameterCm, 36)
        XCTAssertEqual(settings.yeast, .fresh)
        XCTAssertEqual(settings.oven, .home)
        XCTAssertNil(settings.hydrationOverride)
        XCTAssertTrue(DoughCalculator.fits(settings, tubLitres: 0.75))

        let result = DoughCalculator.calculate(settings)
        XCTAssertEqual(result.ingredients.first?.note, "Vetemjöl special / tipo 00, 12–14 % protein")
    }

    func testOvenDeterminesOilAndSugarForBothMethods() {
        for glutenFree in [false, true] {
            var settings = DoughSettings(glutenFree: glutenFree)
            let home = DoughCalculator.formula(for: settings)
            XCTAssertEqual(home.sugar, 2)
            XCTAssertEqual(home.oil, glutenFree ? 5 : 3.3)

            settings.oven = .pizza
            let pizza = DoughCalculator.formula(for: settings)
            XCTAssertEqual(pizza.sugar, 0)
            XCTAssertEqual(pizza.oil, 1)
            XCTAssertFalse(DoughCalculator.calculate(settings).ingredients.contains { $0.name == "Sugar" })
            XCTAssertFalse(DoughCalculator.instructions(settings).contains { $0.text.contains("sugar") })
            XCTAssertFalse(DoughCalculator.recipeText(settings).localizedCaseInsensitiveContains("sugar"))
        }
    }

    func testEachOvenAndMethodEndsInATimedBake() throws {
        for glutenFree in [false, true] {
            var settings = DoughSettings(glutenFree: glutenFree)
            let homeSteps = DoughCalculator.instructions(settings)
            let homeBake = try XCTUnwrap(homeSteps.last)
            XCTAssertEqual(homeBake.number, homeSteps.count)
            // Default home oven: pizza setting at 300 °C.
            XCTAssertEqual(homeBake.timer, StepTimer(min: 300))
            XCTAssertTrue(homeBake.text.contains("300 °C"))
            XCTAssertTrue(homeBake.text.contains("5–7 min"))
            XCTAssertFalse(homeBake.isFermentation)

            settings.oven = .pizza
            let pizzaSteps = DoughCalculator.instructions(settings)
            let pizzaBake = try XCTUnwrap(pizzaSteps.last)
            XCTAssertEqual(pizzaBake.number, pizzaSteps.count)
            XCTAssertEqual(pizzaBake.timer, StepTimer(min: 60))
            XCTAssertTrue(pizzaBake.text.contains("60–90 s"))
            XCTAssertFalse(pizzaBake.isFermentation)
            XCTAssertNotEqual(pizzaBake.id, homeBake.id)
            XCTAssertEqual(pizzaSteps.dropLast().map(\.id), homeSteps.dropLast().map(\.id))
            XCTAssertTrue(DoughCalculator.recipeText(settings).contains(pizzaBake.text))
        }
    }

    func testHydrationOverrideAndLocaleAwareRecipeText() throws {
        var settings = DoughSettings(oven: .pizza, hydrationOverride: 62.5)
        let result = DoughCalculator.calculate(settings)
        let water = try XCTUnwrap(result.ingredients.first { $0.name == "Water" })
        XCTAssertEqual(result.hydration, 62.5)
        XCTAssertEqual(water.bakersPercent, 62.5)
        XCTAssertEqual(result.water / result.flour, 0.625, accuracy: 0.0001)
        let separator = try XCTUnwrap(Locale.current.decimalSeparator)
        XCTAssertTrue(DoughCalculator.recipeText(settings).contains("Hydration: 62\(separator)5 %"))
        XCTAssertEqual(DoughCalculator.fmtLitres(0.75), "0\(separator)75 L")

        settings.glutenFree = true
        XCTAssertEqual(DoughCalculator.calculate(settings).hydration, 80)
        settings.glutenFree = false
        XCTAssertEqual(DoughCalculator.calculate(settings).hydration, 62.5)
        settings.hydrationOverride = nil
        XCTAssertEqual(DoughCalculator.calculate(settings).hydration, 62)
    }

    func testLegacySettingsDecodeAndNewFieldsRoundTrip() throws {
        let legacy = Data("""
        {"diameterCm":40,"count":3,"thickness":"Thin","glutenFree":false,"yeast":"Active dry"}
        """.utf8)
        let decoded = try JSONDecoder().decode(DoughSettings.self, from: legacy)
        XCTAssertEqual(decoded, DoughSettings(diameterCm: 40, count: 3, thickness: .thin, yeast: .activeDry))

        let updated = DoughSettings(oven: .pizza, hydrationOverride: 62.5)
        let encoded = try JSONEncoder().encode(updated)
        XCTAssertEqual(try JSONDecoder().decode(DoughSettings.self, from: encoded), updated)
    }

    func testFreshYeastNoteUsesACubeFraction() throws {
        let result = DoughCalculator.calculate(DoughSettings(diameterCm: 30, count: 4))
        let yeast = try XCTUnwrap(result.ingredients.first { $0.name == "Yeast" })
        XCTAssertEqual(yeast.note, "Fresh · ≈ 1/8 of a 50 g cube")
        XCTAssertGreaterThan(yeast.grams, 0)

        let small = DoughCalculator.calculate(DoughSettings(diameterCm: 25, count: 1, thickness: .thin))
        XCTAssertEqual(small.ingredients.first { $0.name == "Yeast" }?.note, "Fresh · < 1/16 of a 50 g cube")
    }

    func testLabelBakeByDateUsesTheFermentationWindow() {
        let mixedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let regular = BatchLabel(settings: DoughSettings(), mixedAt: mixedAt)
        let glutenFree = BatchLabel(settings: DoughSettings(glutenFree: true), mixedAt: mixedAt)
        XCTAssertEqual(regular.bakeBy, mixedAt.addingTimeInterval(4 * 86_400))
        XCTAssertEqual(glutenFree.bakeBy, mixedAt.addingTimeInterval(2 * 3600))
    }

    @MainActor
    func testLabelArtworkRendersAtThreeTimesScale() throws {
        let label = BatchLabel(settings: DoughSettings(oven: .pizza), mixedAt: .now)
        let image = try XCTUnwrap(label.render())
        XCTAssertEqual(image.scale, 3)
        XCTAssertEqual(image.cgImage?.width, 1020)
        XCTAssertNotNil(image.pngData())
    }

    func testOvenTemperatureSetsTheBakeTime() throws {
        var s = DoughSettings(ovenMaxC: 250)
        XCTAssertTrue(try XCTUnwrap(DoughCalculator.instructions(s).last).text.contains("8–10 min"))
        s.ovenMaxC = 270
        XCTAssertEqual(try XCTUnwrap(DoughCalculator.instructions(s).last).timer, StepTimer(min: 360))
        s.oven = .pizza; s.ovenMaxC = nil
        XCTAssertEqual(s.ovenC, 450)
        XCTAssertTrue(try XCTUnwrap(DoughCalculator.instructions(s).last).text.contains("450 °C"))
    }
}
