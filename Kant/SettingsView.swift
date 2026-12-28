import SwiftUI

/// Things set once for your kitchen rather than per bake. Uses the same @AppStorage keys as the main screen.
struct SettingsView: View {
    /// The current recipe, for showing defaults such as the recipe's own hydration.
    let settings: DoughSettings

    @AppStorage("oven") private var oven: Oven = .home
    @AppStorage("ovenMaxC") private var ovenMaxC = 0
    @AppStorage("yeast") private var yeastRaw = DoughSettings.defaultYeast.rawValue
    @AppStorage("tubLitres") private var tubLitres: Double = 0.75
    @AppStorage("hydrationOverride") private var hydrationOverrideValue = 0.0
    @AppStorage("yeastScale") private var yeastScaleValue = 0.0
    @Environment(\.dismiss) private var dismiss

    private var ovenC: Int { ovenMaxC == 0 ? oven.defaultMaxC : ovenMaxC }

    private var hydration: Double {
        var s = settings
        s.hydrationOverride = hydrationOverrideValue == 0 ? nil : hydrationOverrideValue
        return DoughCalculator.formula(for: s).water
    }

    private var yeastScale: Double { yeastScaleValue == 0 ? 1 : yeastScaleValue }

    /// The yeast's baker's % with the current scale, in the chosen yeast type.
    private var yeastPercent: Double {
        var s = settings
        s.yeast = YeastType(rawValue: yeastRaw) ?? s.yeast
        s.yeastScale = yeastScaleValue == 0 ? nil : yeastScaleValue
        return DoughCalculator.formula(for: s).yeast * s.yeast.factor
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Oven", selection: $oven) {
                        ForEach(Oven.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                    Stepper(value: Binding(get: { ovenC }, set: { ovenMaxC = $0 == oven.defaultMaxC ? 0 : $0 }),
                            in: oven.maxCRange, step: 10) {
                        LabeledContent("Max temperature", value: "\(ovenC) °C")
                    }
                } header: {
                    Text("Oven")
                } footer: {
                    let w = oven.bakeWindow(atC: ovenC)
                    Text(oven == .home
                         ? "Bake time at \(ovenC) °C: \(Int(w.lowerBound / 60))–\(Int(w.upperBound / 60)) min on a preheated steel or stone. Use the pizza setting if your oven has one."
                         : "Bake time at \(ovenC) °C: \(Int(w.lowerBound))–\(Int(w.upperBound)) s. A pizza oven also drops the sugar and most of the oil.")
                }

                Section {
                    Picker("Yeast", selection: $yeastRaw) {
                        ForEach(YeastType.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    Stepper(value: Binding(get: { yeastScale },
                                           set: { yeastScaleValue = abs($0 - 1) < 0.001 ? 0 : ($0 * 10).rounded() / 10 }),
                            in: DoughSettings.yeastScaleRange, step: DoughSettings.yeastScaleIncrement) {
                        LabeledContent("Yeast amount", value: "\(Int((yeastScale * 100).rounded())) %")
                    }
                    if settings.glutenFree {
                        LabeledContent("Hydration", value: DoughCalculator.fmtPct(hydration))
                    } else {
                        Stepper(value: Binding(get: { hydration }, set: { hydrationOverrideValue = $0 }),
                                in: DoughSettings.hydrationRange, step: DoughSettings.hydrationIncrement) {
                            LabeledContent("Hydration", value: DoughCalculator.fmtPct(hydration))
                        }
                        if hydrationOverrideValue != 0 {
                            Button("Reset hydration to the recipe's \(DoughCalculator.fmtPct(DoughCalculator.formula(for: DoughSettings(thickness: settings.thickness)).water))") {
                                hydrationOverrideValue = 0
                            }
                        }
                    }
                } header: {
                    Text("Dough")
                } footer: {
                    Text("Yeast: \(DoughCalculator.fmtPct(yeastPercent)) of the flour (\(Int((yeastScale * 100).rounded())) % of the recipe's amount). Use less if the dough rises too much in your fridge or for a longer ferment.")
                }

                Section {
                    Picker("Tub size", selection: $tubLitres) {
                        ForEach(DoughCalculator.tubSizes, id: \.self) { Text(DoughCalculator.fmtLitres($0)).tag($0) }
                    }
                } header: {
                    Text("Dough tubs")
                } footer: {
                    if let maxD = DoughCalculator.maxDiameter(settings, tubLitres: tubLitres) {
                        Text("One ball per tub fits pizzas up to \(maxD) cm at \(settings.thickness.rawValue.lowercased()) thickness.")
                    }
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.bg)
            .tint(.cobalt)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
