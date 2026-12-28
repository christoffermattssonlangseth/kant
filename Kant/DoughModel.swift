import Foundation

enum Thickness: String, CaseIterable, Identifiable, Codable {
    case thin = "Thin", regular = "Regular", thick = "Thick"
    var id: String { rawValue }

    /// Grams of dough per cm² of pizza. Regular gives a 480 g ball for a 40.6 cm (16") pizza.
    var gramsPerSquareCm: Double {
        switch self {
        case .thin: 0.30
        case .regular: 0.37
        case .thick: 0.46
        }
    }
}

enum YeastType: String, CaseIterable, Identifiable, Codable {
    case activeDry = "Active dry", instant = "Instant", fresh = "Fresh"
    var id: String { rawValue }

    /// Multiplier relative to active dry yeast.
    var factor: Double {
        switch self {
        case .activeDry: 1.0
        case .instant: 0.75
        case .fresh: 2.5
        }
    }
}

enum Oven: String, CaseIterable, Identifiable, Codable {
    case home = "Home oven"
    case pizza = "Pizza oven"

    var id: String { rawValue }

    /// The owner's oven maximum when none is set: a home oven with a pizza setting reaches 300 °C.
    var defaultMaxC: Int {
        switch self {
        case .home: 300
        case .pizza: 450
        }
    }

    /// What can be set in Settings, in 10 °C steps.
    var maxCRange: ClosedRange<Int> {
        switch self {
        case .home: 220...320
        case .pizza: 350...500
        }
    }

    /// Bake window in seconds for a given oven temperature, hotter is faster.
    func bakeWindow(atC c: Int) -> ClosedRange<TimeInterval> {
        switch self {
        case .home:
            if c >= 290 { return 300...420 }   // 5–7 min
            if c >= 260 { return 360...480 }   // 6–8 min
            return 480...600                   // 8–10 min
        case .pizza:
            if c >= 450 { return 60...90 }
            if c >= 400 { return 90...120 }
            return 120...180
        }
    }
}

struct Ingredient: Identifiable, Equatable {
    let name: String
    let note: String?
    let grams: Double
    let bakersPercent: Double
    var id: String { name }
}

struct DoughSettings: Equatable, Codable {
    static let defaultDiameterCm = 36.0
    static let defaultYeast = YeastType.fresh
    static let hydrationRange = 55.0...70.0
    static let hydrationIncrement = 0.5
    /// Yeast as a share of the recipe's amount: less for a warm fridge or a long ferment.
    static let yeastScaleRange = 0.4...1.5
    static let yeastScaleIncrement = 0.1

    var diameterCm: Double = DoughSettings.defaultDiameterCm
    var count: Int = 6
    var thickness: Thickness = .regular
    var glutenFree: Bool = false
    var yeast: YeastType = DoughSettings.defaultYeast
    var oven: Oven = .home
    var hydrationOverride: Double? = nil
    /// Share of the recipe's yeast, e.g. 0.7; nil means the recipe's own amount.
    var yeastScale: Double? = nil
    /// The oven's maximum temperature in °C; nil means the oven's default.
    var ovenMaxC: Int? = nil

    var ovenC: Int { ovenMaxC ?? oven.defaultMaxC }

    private enum CodingKeys: String, CodingKey {
        case diameterCm, count, thickness, glutenFree, yeast, oven, hydrationOverride, yeastScale, ovenMaxC
    }

    init(diameterCm: Double = DoughSettings.defaultDiameterCm, count: Int = 6, thickness: Thickness = .regular,
         glutenFree: Bool = false, yeast: YeastType = DoughSettings.defaultYeast, oven: Oven = .home,
         hydrationOverride: Double? = nil, yeastScale: Double? = nil, ovenMaxC: Int? = nil) {
        self.diameterCm = diameterCm; self.count = count; self.thickness = thickness
        self.glutenFree = glutenFree; self.yeast = yeast; self.oven = oven
        self.hydrationOverride = hydrationOverride
        self.yeastScale = yeastScale
        self.ovenMaxC = ovenMaxC
    }

    /// Tolerant decoding: a saved batch or last bake from an older version keeps working when fields are added.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DoughSettings()
        diameterCm = try c.decodeIfPresent(Double.self, forKey: .diameterCm) ?? d.diameterCm
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? d.count
        thickness = try c.decodeIfPresent(Thickness.self, forKey: .thickness) ?? d.thickness
        glutenFree = try c.decodeIfPresent(Bool.self, forKey: .glutenFree) ?? d.glutenFree
        yeast = try c.decodeIfPresent(YeastType.self, forKey: .yeast) ?? d.yeast
        oven = try c.decodeIfPresent(Oven.self, forKey: .oven) ?? d.oven
        hydrationOverride = try c.decodeIfPresent(Double.self, forKey: .hydrationOverride)
        yeastScale = try? c.decodeIfPresent(Double.self, forKey: .yeastScale)
        ovenMaxC = try c.decodeIfPresent(Int.self, forKey: .ovenMaxC)
    }
}

struct DoughResult {
    let ballWeight: Double
    let totalDough: Double
    let flour: Double
    let water: Double
    let hydration: Double
    let ingredients: [Ingredient]
    let fermentation: String
    let label: String
}

/// A countdown attached to a method step. `max` makes it a window ("ready from … until …").
struct StepTimer: Equatable, Codable {
    var min: TimeInterval
    var max: TimeInterval? = nil

    var label: String {
        guard let max else { return Self.format(min) }
        return Self.formatRange(min, max)
    }

    static func format(_ t: TimeInterval) -> String {
        if t >= 86400 { let d = Int(t / 86400); return "\(d) day\(d == 1 ? "" : "s")" }
        if t >= 3600 { return "\(Int(t / 3600)) h" }
        return "\(Int(t / 60)) min"
    }

    static func formatRange(_ a: TimeInterval, _ b: TimeInterval) -> String {
        if a >= 86400 { return "\(Int(a / 86400))–\(Int(b / 86400)) days" }
        if a >= 3600 { return "\(Int(a / 3600))–\(Int(b / 3600)) h" }
        return "\(Int(a / 60))–\(Int(b / 60)) min"
    }
}

struct MethodStepModel: Identifiable, Equatable {
    let id: String
    let number: Int
    let text: String
    let timer: StepTimer?
    let isFermentation: Bool
    /// A short practical hint under the step.
    var note: String? = nil
}

enum DoughCalculator {
    /// The balls rise most once they warm up, so tubs that held them in the fridge can overflow.
    static let roomRestNote = "Tubs tight? Rest the balls on a well-floured tray (not parchment, it sticks), spaced apart and covered."

    /// Extra dough to cover what sticks to the bowl and hands.
    static let lossFactor = 1.0075

    /// Baker's percentages (flour = 100 %).
    struct Formula {
        var water: Double
        var yeast: Double // active dry
        var salt: Double
        var sugar: Double
        var oil: Double
        var psyllium: Double = 0
    }

    static func formula(for s: DoughSettings) -> Formula {
        var f = Formula(water: 62, yeast: 0.4, salt: 2.5, sugar: 2, oil: 3.3)
        if s.glutenFree {
            // GF blends absorb much more water and need a binder.
            f.water = 80
            f.yeast = 1.0
            f.oil = 5
            f.psyllium = 4
        } else if let hydration = s.hydrationOverride {
            f.water = min(max(hydration, DoughSettings.hydrationRange.lowerBound),
                          DoughSettings.hydrationRange.upperBound)
        }
        if s.oven == .pizza {
            f.sugar = 0
            f.oil = 1
        }
        if let scale = s.yeastScale {
            f.yeast *= min(max(scale, DoughSettings.yeastScaleRange.lowerBound), DoughSettings.yeastScaleRange.upperBound)
        }
        return f
    }

    static func calculate(_ s: DoughSettings) -> DoughResult {
        let radius = s.diameterCm / 2
        let ball = (Double.pi * radius * radius * s.thickness.gramsPerSquareCm).rounded()
        let total = ball * Double(s.count)

        let f = formula(for: s)
        let yeastPct = f.yeast * s.yeast.factor
        let sumPct = 100 + f.water + yeastPct + f.salt + f.sugar + f.oil + f.psyllium
        let flour = total * lossFactor * 100 / sumPct
        func g(_ pct: Double) -> Double { flour * pct / 100 }

        let yeastGrams = g(yeastPct)
        let yeastNote = s.yeast == .fresh ? freshYeastNote(grams: yeastGrams) : s.yeast.rawValue
        var items: [Ingredient] = [
            s.glutenFree
                ? Ingredient(name: "GF flour blend", note: "Pizza-style blend", grams: flour, bakersPercent: 100)
                : Ingredient(name: "Bread flour", note: "Vetemjöl special / tipo 00, 12–14 % protein", grams: flour, bakersPercent: 100),
            Ingredient(name: "Water", note: s.glutenFree ? "Lukewarm, about 35 °C" : "Cold, under 15 °C",
                       grams: g(f.water), bakersPercent: f.water),
            Ingredient(name: "Yeast", note: yeastNote, grams: yeastGrams, bakersPercent: yeastPct),
            Ingredient(name: "Salt", note: nil, grams: g(f.salt), bakersPercent: f.salt),
        ]
        if f.sugar > 0 {
            items.append(Ingredient(name: "Sugar", note: nil, grams: g(f.sugar), bakersPercent: f.sugar))
        }
        items.append(Ingredient(name: "Olive oil", note: nil, grams: g(f.oil), bakersPercent: f.oil))
        if f.psyllium > 0 {
            items.append(Ingredient(name: "Psyllium husk", note: "Binder", grams: g(f.psyllium), bakersPercent: f.psyllium))
        }

        return DoughResult(
            ballWeight: ball,
            totalDough: total,
            flour: flour,
            water: g(f.water),
            hydration: f.water,
            ingredients: items,
            fermentation: s.glutenFree ? "Rise 1–2 hours" : "Cold ferment 2–4 days",
            label: s.glutenFree ? "Gluten-free dough" : "\(s.thickness.rawValue) dough"
        )
    }

    private static func freshYeastNote(grams: Double) -> String {
        let cubeGrams = 50.0
        let divisions = 16
        let portions = Int((grams / cubeGrams * Double(divisions)).rounded())
        guard grams >= cubeGrams / Double(divisions) else {
            return "Fresh · < 1/16 of a 50 g cube"
        }

        let wholeCubes = portions / divisions
        let remainder = portions % divisions
        guard remainder > 0 else {
            let unit = wholeCubes == 1 ? "cube" : "cubes"
            return "Fresh · ≈ \(wholeCubes) × 50 g \(unit)"
        }

        var numerator = remainder
        var denominator = divisions
        while numerator.isMultiple(of: 2) {
            numerator /= 2
            denominator /= 2
        }
        let fraction = "\(numerator)/\(denominator)"
        if wholeCubes == 0 {
            return "Fresh · ≈ \(fraction) of a 50 g cube"
        }
        return "Fresh · ≈ \(wholeCubes) \(fraction) × 50 g cubes"
    }

    struct ContainerTip: Equatable {
        /// Volume of a container for one ball, in litres.
        let litresPerBall: Double
        /// Floor space per ball in a shared dough box, in cm (square).
        let boxSpacingCm: Int
        let boxHeightCm: Int

        var single: String {
            "One ball per container: \(DoughCalculator.fmtLitres(litresPerBall)), round and lidded, lightly oiled."
        }
        func shared(count: Int) -> String {
            "Or all \(count) in one dough box: about \(boxSpacingCm) × \(boxSpacingCm) cm of floor per ball, at least \(boxHeightCm) cm tall."
        }
    }

    /// Dough is about 1.05 g/ml. At the recipe's full yeast a lidded tub needs ~2.5× the ball's volume: pizzerias
    /// get by with 2× (a 250 g ball in a 0.5 L tub), but a home fridge runs warmer. Less yeast rises less, so the
    /// headroom follows the yeast amount: 1 + 1.5 × scale (2.5× at 100 %, about 2× at 70 %).
    static let tubGrowth = 2.5

    static func tubGrowth(_ s: DoughSettings) -> Double {
        let scale = min(max(s.yeastScale ?? 1, DoughSettings.yeastScaleRange.lowerBound), DoughSettings.yeastScaleRange.upperBound)
        return 1 + (tubGrowth - 1) * scale
    }

    static func containerTip(_ s: DoughSettings) -> ContainerTip {
        let ball = calculate(s).ballWeight
        let growth = tubGrowth(s)
        let litres = max(0.5, (ball / 1.05 * growth / 1000 * 4).rounded(.up) / 4) // nearest 0.25 L up
        let spacing = Int((15 * (ball / 465).squareRoot()).rounded())
        return ContainerTip(litresPerBall: litres, boxSpacingCm: max(10, spacing), boxHeightCm: ball > 350 ? 8 : 6)
    }

    // MARK: Tub fit (same headroom rule as containerTip)

    static let tubSizes: [Double] = [0.5, 0.75, 1.0, 1.5]

    static func maxBallGrams(tubLitres: Double, growth: Double = tubGrowth) -> Double { tubLitres * 1000 * 1.05 / growth }

    static func fits(_ s: DoughSettings, tubLitres: Double) -> Bool {
        calculate(s).ballWeight <= maxBallGrams(tubLitres: tubLitres, growth: tubGrowth(s))
    }

    /// Largest whole-cm pizza (25–50) whose ball fits the tub at the current thickness, or nil if even 25 cm doesn't.
    static func maxDiameter(_ s: DoughSettings, tubLitres: Double) -> Int? {
        var t = s
        for d in stride(from: 50, through: 25, by: -1) {
            t.diameterCm = Double(d)
            if fits(t, tubLitres: tubLitres) { return d }
        }
        return nil
    }

    static func fmtLitres(_ l: Double) -> String {
        "\(l.formatted(.number.precision(.fractionLength(0...2)))) L"
    }

    static func instructions(_ s: DoughSettings) -> [MethodStepModel] {
        let yeast = s.yeast.rawValue.lowercased()
        let m = 60.0, h = 3600.0, d = 86400.0
        let usesSugar = s.oven == .home
        let steps: [(String, StepTimer?, Bool)]
        if s.glutenFree {
            steps = [
                ("Warm water to about 35 °C", nil, false),
                ("Mix water + \(yeast) yeast" + (usesSugar ? " + sugar" : ""), nil, false),
                ("Add GF flour, psyllium + olive oil, mix 3 min", StepTimer(min: 3 * m), false),
                ("Add salt, mix 2 more minutes", StepTimer(min: 2 * m), false),
                ("Rest 10 min so the psyllium sets", StepTimer(min: 10 * m), false),
                ("Shape into balls with oiled hands", nil, false),
                ("Cover, rise 1–2 hours at room temp", StepTimer(min: 1 * h, max: 2 * h), true),
                ("Press out the dough with oiled hands", nil, false),
            ]
        } else {
            steps = [
                ("Cool water to under 15 °C", nil, false),
                ("Mix water + \(yeast) yeast", nil, false),
                ("Add flour + olive oil, mix 2 min", StepTimer(min: 2 * m), false),
                (usesSugar ? "Add sugar and salt on low" : "Add salt on low", nil, false),
                ("Mix 10 more minutes", StepTimer(min: 10 * m), false),
                ("Cover, rest 1–3 hours", StepTimer(min: 1 * h, max: 3 * h), false),
                ("Shape into balls, seal seam", nil, false),
                ("Refrigerate 2–4 days (3 ideal)", StepTimer(min: 2 * d, max: 4 * d), true),
                ("Out of the fridge, rest 4–5 hours at room temp", StepTimer(min: 4 * h, max: 5 * h), false),
            ]
        }
        let prefix = s.glutenFree ? "gf" : "reg"
        let method = steps.enumerated().map { n, step in
            MethodStepModel(id: "\(prefix)-\(n)", number: n + 1, text: step.0, timer: step.1, isFermentation: step.2,
                            note: !s.glutenFree && n > 0 && steps[n - 1].2 ? roomRestNote : nil)
        }

        // The timer prompts a first doneness check, using the start of the bake window.
        let window = s.oven.bakeWindow(atC: s.ovenC)
        func span(_ w: ClosedRange<TimeInterval>) -> String {
            w.upperBound <= 180 ? "\(Int(w.lowerBound))–\(Int(w.upperBound)) s" : "\(Int(w.lowerBound / 60))–\(Int(w.upperBound / 60)) min"
        }
        let text: String
        switch s.oven {
        case .home:
            text = "Heat the oven to \(s.ovenC) °C (pizza setting) with a steel or stone on the top rack for 45 min. Bake for \(span(window))."
        case .pizza:
            text = "Bake at \(s.ovenC) °C for \(span(window)), turning as it bakes."
        }
        let bake = MethodStepModel(
            id: "\(prefix)-bake-\(s.oven == .home ? "home" : "pizza")", number: method.count + 1,
            text: text, timer: StepTimer(min: window.lowerBound), isFermentation: false
        )
        return method + [bake]
    }

    static func recipeText(_ s: DoughSettings) -> String {
        let r = calculate(s)
        var lines = [
            "\(r.label): \(s.count) × \(Int(s.diameterCm)) cm",
            "Dough ball: \(Int(r.ballWeight)) g each",
            "Hydration: \(fmtPct(r.hydration))",
            "",
        ]
        for i in r.ingredients {
            lines.append("• \(i.name)\(i.note.map { " (\($0))" } ?? ""): \(fmtGrams(i.grams)) · \(fmtPct(i.bakersPercent))")
        }
        lines.append("")
        for step in instructions(s) {
            lines.append("\(step.number). \(step.text)\(step.note.map { " \($0)" } ?? "")")
        }
        let tip = containerTip(s)
        lines.append("")
        lines.append("Containers: \(tip.single) \(tip.shared(count: s.count))")
        return lines.joined(separator: "\n")
    }

    static func fmtGrams(_ g: Double) -> String {
        g < 10 ? String(format: "%.1f g", g) : "\(Int(g.rounded())) g"
    }

    static func fmtPct(_ p: Double) -> String {
        let digits = p < 1 ? 2 : 1
        return "\(p.formatted(.number.precision(.fractionLength(0...digits)))) %"
    }
}
