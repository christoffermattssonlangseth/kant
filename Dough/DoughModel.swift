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

struct Ingredient: Identifiable, Equatable {
    let name: String
    let note: String?
    let grams: Double
    let bakersPercent: Double
    var id: String { name }
}

struct DoughSettings: Equatable, Codable {
    var diameterCm: Double = 40
    var count: Int = 6
    var thickness: Thickness = .regular
    var glutenFree: Bool = false
    var yeast: YeastType = .activeDry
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
}

enum DoughCalculator {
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

        var items: [Ingredient] = [
            s.glutenFree
                ? Ingredient(name: "GF flour blend", note: "Pizza-style blend", grams: flour, bakersPercent: 100)
                : Ingredient(name: "Bread flour", note: "12–14 % protein", grams: flour, bakersPercent: 100),
            Ingredient(name: "Water", note: s.glutenFree ? "Lukewarm, about 35 °C" : "Cold, under 15 °C",
                       grams: g(f.water), bakersPercent: f.water),
            Ingredient(name: "Yeast", note: s.yeast.rawValue, grams: g(yeastPct), bakersPercent: yeastPct),
            Ingredient(name: "Salt", note: nil, grams: g(f.salt), bakersPercent: f.salt),
            Ingredient(name: "Sugar", note: nil, grams: g(f.sugar), bakersPercent: f.sugar),
            Ingredient(name: "Olive oil", note: nil, grams: g(f.oil), bakersPercent: f.oil),
        ]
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

    /// Dough is about 1.05 g/ml; a wide lidded tub needs ~2× its volume (pizzeria practice: a 250 g ball in a 0.5 L, 12 cm tub).
    static func containerTip(_ s: DoughSettings) -> ContainerTip {
        let ball = calculate(s).ballWeight
        let growth = 2.0
        let litres = max(0.5, (ball / 1.05 * growth / 1000 * 4).rounded(.up) / 4) // nearest 0.25 L up
        let spacing = Int((15 * (ball / 465).squareRoot()).rounded())
        return ContainerTip(litresPerBall: litres, boxSpacingCm: max(10, spacing), boxHeightCm: ball > 350 ? 8 : 6)
    }

    // MARK: Tub fit (same 2× headroom rule as containerTip)

    static let tubSizes: [Double] = [0.5, 0.75, 1.0, 1.5]

    static func maxBallGrams(tubLitres: Double) -> Double { tubLitres * 1000 * 1.05 / 2 }

    static func fits(_ s: DoughSettings, tubLitres: Double) -> Bool {
        calculate(s).ballWeight <= maxBallGrams(tubLitres: tubLitres)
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
        l.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(l)) L" : String(format: "%g L", l)
    }

    static func instructions(_ s: DoughSettings) -> [MethodStepModel] {
        let yeast = s.yeast.rawValue.lowercased()
        let m = 60.0, h = 3600.0, d = 86400.0
        let steps: [(String, StepTimer?, Bool)]
        if s.glutenFree {
            steps = [
                ("Warm water to about 35 °C", nil, false),
                ("Mix water + \(yeast) yeast + sugar", nil, false),
                ("Add GF flour, psyllium + olive oil, mix 3 min", StepTimer(min: 3 * m), false),
                ("Add salt, mix 2 more minutes", StepTimer(min: 2 * m), false),
                ("Rest 10 min so the psyllium sets", StepTimer(min: 10 * m), false),
                ("Shape into balls with oiled hands", nil, false),
                ("Cover, rise 1–2 hours at room temp", StepTimer(min: 1 * h, max: 2 * h), true),
                ("Press out on parchment, bake hot", nil, false),
            ]
        } else {
            steps = [
                ("Cool water to under 15 °C", nil, false),
                ("Mix water + \(yeast) yeast", nil, false),
                ("Add flour + olive oil, mix 2 min", StepTimer(min: 2 * m), false),
                ("Add sugar and salt on low", nil, false),
                ("Mix 10 more minutes", StepTimer(min: 10 * m), false),
                ("Cover, rest 1–3 hours", StepTimer(min: 1 * h, max: 3 * h), false),
                ("Shape into balls, seal seam", nil, false),
                ("Refrigerate 2–4 days (3 ideal)", StepTimer(min: 2 * d, max: 4 * d), true),
                ("Bring to room temp, 2–3 hours", StepTimer(min: 2 * h, max: 3 * h), false),
            ]
        }
        let prefix = s.glutenFree ? "gf" : "reg"
        return steps.enumerated().map { n, step in
            MethodStepModel(id: "\(prefix)-\(n)", number: n + 1, text: step.0, timer: step.1, isFermentation: step.2)
        }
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
            lines.append("\(step.number). \(step.text)")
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
        let f = NumberFormatter()
        f.maximumFractionDigits = p < 1 ? 2 : 1
        f.minimumIntegerDigits = 1
        return "\(f.string(from: NSNumber(value: p)) ?? "\(p)") %"
    }
}
