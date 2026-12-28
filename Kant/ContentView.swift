import SwiftUI

// MARK: - Porcelain & Ink theme (adaptive colors live in the asset catalog)

extension Color {
    static let bg = Color("Background")
    static let surface = Color("Surface")
    static let cobalt = Color("Cobalt")
    static let jade = Color("Jade")
    static let ink = Color("Ink")
    static let muted = Color("Muted")
    static let onCobalt = Color("OnCobalt")
}

struct ContentView: View {
    @AppStorage("diameterCm") private var diameterCm = DoughSettings.defaultDiameterCm
    @AppStorage("count") private var countValue: Double = 6
    @AppStorage("thickness") private var thicknessRaw: String = Thickness.regular.rawValue
    @AppStorage("glutenFree") private var glutenFree: Bool = false
    @AppStorage("yeast") private var yeastRaw = DoughSettings.defaultYeast.rawValue
    @AppStorage("tubLitres") private var tubLitres: Double = 0.75
    @AppStorage("oven") private var oven: Oven = .home
    @AppStorage("hydrationOverride") private var hydrationOverrideValue = 0.0
    @AppStorage("yeastScale") private var yeastScaleValue = 0.0
    @AppStorage("ovenMaxC") private var ovenMaxC = 0
    @State private var showSettings = false

    @State private var copied = false
    @State private var batchLabel: BatchLabel?
    @State private var methodOpen = true
    @State private var timers = StepTimers()
    @State private var store = BatchStore()
    @State private var showEndBatch = false
    @State private var showJournal = false
    /// A step waiting for "Mark done?" confirmation.
    @State private var confirmDone: MethodStepModel?

    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkSize: CGFloat = 38
    @ScaledMetric(relativeTo: .title) private var headingSize: CGFloat = 23
    @ScaledMetric(relativeTo: .largeTitle) private var heroNumberSize: CGFloat = 36
    @ScaledMetric(relativeTo: .title2) private var valueSize: CGFloat = 22
    @ScaledMetric(relativeTo: .caption) private var tubMarkerHeight: CGFloat = 26
    @Environment(\.dynamicTypeSize) private var typeSize

    private var settings: DoughSettings {
        DoughSettings(
            diameterCm: diameterCm,
            count: Int(countValue),
            thickness: Thickness(rawValue: thicknessRaw) ?? .regular,
            glutenFree: glutenFree,
            yeast: YeastType(rawValue: yeastRaw) ?? DoughSettings.defaultYeast,
            oven: oven,
            hydrationOverride: hydrationOverrideValue == 0 ? nil : hydrationOverrideValue,
            yeastScale: yeastScaleValue == 0 ? nil : yeastScaleValue,
            ovenMaxC: ovenMaxC == 0 ? nil : ovenMaxC
        )
    }

    /// What the recipe card and method show: the frozen batch while one is live, otherwise the calculator.
    private var shown: DoughSettings { store.batch?.settings ?? settings }
    private var planCovered: Set<String> { store.batch?.planCoveredStepIDs ?? [] }

    /// Ticking a step asks first; unticking (an undo) does not.
    private func requestToggle(_ step: MethodStepModel) {
        if store.batch?.completedSteps.contains(step.id) == true {
            withAnimation(.snappy) { store.toggleStep(step.id) }
        } else {
            confirmDone = step
        }
    }

    /// Marks a step done and stops its timer if one is running.
    private func markDone(_ step: MethodStepModel) {
        if timers.timer(for: step.id) != nil { timers.cancel(step.id) }
        withAnimation(.snappy) { store.toggleStep(step.id) }
    }

    private func doneMessage(_ step: MethodStepModel) -> String {
        guard let t = timers.timer(for: step.id) else { return step.text }
        let now = Date()
        if t.isReady(at: now) { return "\(step.text)\n\nThis also clears its finished timer." }
        let left = t.readyAt.timeIntervalSince(now)
        let f = DateComponentsFormatter()
        f.allowedUnits = left >= 3600 ? [.day, .hour, .minute] : [.minute, .second]
        f.unitsStyle = .short
        f.maximumUnitCount = 2
        return "\(step.text)\n\nIts timer still has \(f.string(from: left) ?? "time") left and will be stopped."
    }

    /// Loads saved settings into the calculator ("Make again").
    private func apply(_ s: DoughSettings) {
        diameterCm = s.diameterCm
        countValue = Double(s.count)
        thicknessRaw = s.thickness.rawValue
        glutenFree = s.glutenFree
        yeastRaw = s.yeast.rawValue
        oven = s.oven
        hydrationOverrideValue = s.hydrationOverride ?? 0
        yeastScaleValue = s.yeastScale ?? 0
        ovenMaxC = s.ovenMaxC ?? 0
    }

    var body: some View {
        let result = DoughCalculator.calculate(shown)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    doughSection
                    if let batch = store.batch {
                        BatchBanner(store: store, batch: batch, timers: timers, showEnd: $showEndBatch)
                    }
                    recipeSection(result)
                    if let bake = store.lastBake {
                        LastBakeRow(bake: bake, count: store.journal.count, photos: store.photos,
                                    makeAgain: { apply(bake.settings) }, showAll: { showJournal = true })
                    }
                    methodSection(result)
                }
                .padding(.horizontal, 22)
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .safeAreaInset(edge: .bottom) {
                BatchBar(store: store, timers: timers, requestDone: { requestToggle($0) }, reveal: { id in
                    methodOpen = true
                    withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
                }, showEnd: $showEndBatch)
            }
            #if DEBUG
            .task {
                guard let scene = Demo.scene else { return }
                Demo.seed(store, timers: timers)
                try? await Task.sleep(for: .milliseconds(600))
                switch scene {
                case "journal": showJournal = true
                case "settings": showSettings = true
                case "method":
                    methodOpen = true
                    if let id = Demo.fridgeStepID { proxy.scrollTo(id, anchor: .center) }
                default: break
                }
            }
            #endif
        }
        .animation(.snappy, value: store.batch == nil)
        .keepAwake(during: timers)
        .background(Color.bg.ignoresSafeArea())
        .sheet(isPresented: $showJournal) {
            JournalSheet(store: store) { settings in
                apply(settings)
                showJournal = false
            }
        }
        .onChange(of: planCovered, initial: true) { _, ids in timers.setQuiet(ids) }
        .confirmationDialog(confirmDone.map { "Mark step \($0.number) done?" } ?? "",
                            isPresented: Binding(get: { confirmDone != nil }, set: { if !$0 { confirmDone = nil } }),
                            titleVisibility: .visible,
                            presenting: confirmDone) { step in
            Button(timers.timer(for: step.id) == nil ? "Mark done" : "Mark done and stop timer") { markDone(step) }
            Button("Cancel", role: .cancel) {}
        } message: { step in
            Text(doneMessage(step))
        }
        .tint(.cobalt)
        .sensoryFeedback(.selection, trigger: settings.thickness)
        .sensoryFeedback(.selection, trigger: glutenFree)
    }

    // MARK: 1 · Dough

    private var doughSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("Kant")
                    .font(.system(size: wordmarkSize * 0.8, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.ink)
                Spacer()
                JournalButton { showJournal = true }
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Color.cobalt)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Settings")
            }

            // The rim sits beside the two sliders it reflects: its size follows the pizza size, its marks the count.
            HStack(alignment: .center, spacing: 16) {
                if !typeSize.isAccessibilitySize {
                    PorcelainRim(diameterCm: diameterCm, count: Int(countValue), valueSize: valueSize * 0.85,
                                 progress: store.batch?.progress, scale: 1.05)
                        .frame(width: 124)
                }
                VStack(spacing: 12) {
                    VStack(spacing: 2) {
                        sliderHeader(title: "Pizza size", value: typeSize.isAccessibilitySize ? "\(Int(diameterCm)) cm" : "")
                        Slider(value: $diameterCm, in: 25...50, step: 1) { Text("Pizza size") }
                            .accessibilityValue("\(Int(diameterCm)) centimetres")
                            .sensoryFeedback(.selection, trigger: Int(diameterCm))
                        if let maxDiameter = DoughCalculator.maxDiameter(settings, tubLitres: tubLitres) {
                            tubLimitMarker(maxDiameter)
                        }
                    }
                    VStack(spacing: 2) {
                        sliderHeader(title: "Pizzas", value: "\(Int(countValue))")
                        Slider(value: $countValue, in: 1...12, step: 1) { Text("Number of pizzas") }
                            .sensoryFeedback(.selection, trigger: Int(countValue))
                    }
                }
            }

            Picker("Thickness", selection: $thicknessRaw) {
                ForEach(Thickness.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)

            VStack(spacing: 0) {
                Toggle("Gluten-free", isOn: $glutenFree)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                Divider().padding(.leading, 14)
                // Kitchen settings at a glance; tap to change them.
                Button { showSettings = true } label: {
                    HStack(spacing: 6) {
                        Text(kitchenSummary)
                            .font(.system(size: 14))
                            .foregroundStyle(Color.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.muted.opacity(0.7))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Kitchen settings: \(kitchenSummary)")
            }
            .font(.system(size: 16))
            .foregroundStyle(Color.ink)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.surface))
            .sheet(isPresented: $showSettings) {
                SettingsView(settings: settings)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var kitchenSummary: String {
        let s = settings
        return "\(s.oven == .home ? "Home" : "Pizza oven") \(s.ovenC)° · \(s.yeast.rawValue) yeast\(s.yeastScale.map { " \(Int(($0 * 100).rounded())) %" } ?? "") · \(DoughCalculator.fmtPct(DoughCalculator.formula(for: s).water)) · \(DoughCalculator.fmtLitres(tubLitres)) tubs"
    }

    private func tubLimitMarker(_ diameter: Int) -> some View {
        let tubSize = DoughCalculator.fmtLitres(tubLitres)
        return GeometryReader { geometry in
            let width = geometry.size.width
            let inset = min(14, width / 2)
            let x = inset + (width - 2 * inset) * CGFloat(diameter - 25) / 25
            let labelWidth = min(112, width)
            let labelX = min(max(x, labelWidth / 2), width - labelWidth / 2)

            Capsule()
                .fill(Color.jade)
                .frame(width: 2, height: 6)
                .position(x: x, y: 3)
            Text(tubSize)
                .font(.caption)
                .foregroundStyle(Color.jade)
                .frame(width: labelWidth)
                .position(x: labelX, y: (tubMarkerHeight + 6) / 2)
        }
        .frame(height: tubMarkerHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Maximum for \(tubSize) tubs: \(diameter) centimetres")
    }

    private func sliderHeader(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.muted)
            Spacer()
            Text(value)
                .font(.system(size: valueSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.ink)
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
        }
    }

    // MARK: 2 · Recipe

    private func recipeSection(_ r: DoughResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recipe · \(r.label.lowercased())")
                .font(.system(size: headingSize, weight: .semibold, design: .serif))
                .foregroundStyle(Color.ink)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Int(r.ballWeight))")
                        .font(.system(size: heroNumberSize * 1.25, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: r.ballWeight))
                        .animation(.snappy, value: r.ballWeight)
                    Text("g each")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.muted)
                }
                .foregroundStyle(Color.cobalt)
                Text("\(shown.count) dough balls · \(DoughCalculator.fmtPct(r.hydration)) hydration · \(Int(r.totalDough)) g total")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.muted)
                let fits = DoughCalculator.fits(shown, tubLitres: tubLitres)
                Label(fits ? "Fits your \(DoughCalculator.fmtLitres(tubLitres)) tubs" : "Too big for your \(DoughCalculator.fmtLitres(tubLitres)) tubs",
                      systemImage: fits ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(fits ? Color.jade : Color.orange)
                    .padding(.top, 4)
            }

            ingredientGrid(r)

            VStack(spacing: 6) {
                let actionLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 12))
                actionLayout {
                    Button {
                        UIPasteboard.general.string = DoughCalculator.recipeText(shown)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Label(copied ? "Copied" : "Copy recipe", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Color.onCobalt)
                            .background(Capsule().fill(Color.cobalt))
                    }
                    .sensoryFeedback(.success, trigger: copied) { _, new in new }

                    ShareLink(item: DoughCalculator.recipeText(shown)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Color.cobalt)
                            .background(Capsule().strokeBorder(Color.cobalt, lineWidth: 1.5))
                    }
                }
                Button {
                    batchLabel = BatchLabel(settings: shown, mixedAt: store.batch?.startedAt ?? .now)
                } label: {
                    Label("Batch label", systemImage: "tag")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Color.cobalt)
                }
            }
            .sheet(item: $batchLabel) { BatchLabelSheet(label: $0) }

            if store.batch == nil {
                StartBatchButton { store.start(settings) }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.surface))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.cobalt.opacity(0.18)))
    }

    private func ingredientGrid(_ r: DoughResult) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Ingredient")
                Spacer()
                Text("Baker's %")
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.muted)
            .padding(.bottom, 6)
            Divider()
            ForEach(Array(r.ingredients.enumerated()), id: \.element.id) { n, i in
                if n > 0 { Divider() }
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.name).font(.system(size: 16)).foregroundStyle(Color.ink)
                        if let note = i.note {
                            Text(note).font(.system(size: 13)).foregroundStyle(Color.muted)
                        }
                    }
                    if !typeSize.isAccessibilitySize { Spacer() }
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(DoughCalculator.fmtGrams(i.grams))
                            .font(.system(size: 16, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.ink)
                            .contentTransition(.numericText())
                        Text(DoughCalculator.fmtPct(i.bakersPercent))
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(Color.muted)
                            .frame(minWidth: 48, alignment: .trailing)
                    }
                }
                .padding(.vertical, 7)
                .ingredientCheck(store, id: i.id)
            }
        }
        .animation(.snappy, value: shown)
    }

    // MARK: 3 · Method

    private func methodSection(_ r: DoughResult) -> some View {
        let steps = DoughCalculator.instructions(shown)
        let batch = store.batch
        let plan = batch?.plan
        let railTimes = plan?.railTimes ?? [:]
        return DisclosureGroup(isExpanded: $methodOpen) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(steps) { step in
                    MethodStep(step: step,
                               highlight: step.isFermentation ? r.fermentation : nil,
                               tip: step.isFermentation ? TubFit(settings: shown, tubLitres: $tubLitres, diameterCm: $diameterCm, canResize: batch == nil) : nil,
                               count: shown.count,
                               isLast: step.id == steps.last?.id && plan == nil,
                               timers: timers,
                               check: batch.map { b in
                                   StepCheck(done: b.completedSteps.contains(step.id),
                                             current: b.nextStep?.id == step.id,
                                             toggle: { requestToggle(step) })
                               },
                               planned: railTimes[step.id])
                        .id(step.id)
                }
                if let plan, let batch {
                    PizzaTimeRow(plan: plan, done: batch.nextStep == nil)
                }
            }
            .padding(.top, 18)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Text("Method")
                    .font(.system(size: headingSize, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.ink)
                if !methodOpen {
                    Text(timers.running.isEmpty ? r.fermentation : "\(timers.running.count) timer\(timers.running.count == 1 ? "" : "s") running")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.jade)
                }
            }
        }
        .tint(.muted)
    }
}

// MARK: - Signature elements

/// Two concentric porcelain rings; the outer one has a small break. Grows with the size slider.
private struct PorcelainRim: View {
    let diameterCm: Double
    var count: Int = 1
    let valueSize: CGFloat
    /// Checklist progress of the live batch (0–1); nil when no batch is running.
    var progress: Double? = nil
    /// Drawing scale: 25–50 cm maps to 56–112 pt, times this.
    var scale: CGFloat = 1.45

    private var diameter: CGFloat { 56 + (diameterCm - 25) / 25 * 56 }

    var body: some View {
        let d = diameter * scale
        ZStack {
            Circle()
                .fill(Color("Surface"))
                .frame(width: d * 0.78, height: d * 0.78)
            Circle()
                .stroke(Color.cobalt.opacity(0.35), lineWidth: 1.5)
                .frame(width: d * 0.78, height: d * 0.78)
            // During a batch the rim turns jade and its break closes as steps are ticked off.
            let gap = 0.04 * (1 - min(1, max(0, progress ?? 0)))
            Circle()
                .trim(from: gap, to: 1 - gap)
                .stroke(progress == nil ? Color.cobalt : Color.jade, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-62))
                .frame(width: d, height: d)
            // One hand-painted mark per pizza, spread along the rim and clear of its gap.
            ForEach(0..<count, id: \.self) { i in
                let f = 0.04 + (Double(i) + 0.5) / Double(count) * 0.92
                let angle = Angle.degrees(f * 360 - 62)
                let r = d * 0.445
                Circle()
                    .fill(Color.cobalt)
                    .frame(width: 6, height: 6)
                    .offset(x: r * cos(angle.radians), y: r * sin(angle.radians))
                    .transition(.scale.combined(with: .opacity))
            }
            VStack(spacing: 0) {
                Text("\(Int(diameterCm))")
                    .font(.system(size: valueSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: diameterCm))
                Text("cm").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.muted)
            }
            .foregroundStyle(Color.ink)
        }
        .frame(height: 112 * scale + 8)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: diameterCm)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: count)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: progress)
        .accessibilityHidden(true)
    }
}

private struct MethodStep: View {
    let step: MethodStepModel
    let highlight: String?
    var tip: TubFit? = nil
    var count: Int = 1
    let isLast: Bool
    let timers: StepTimers
    /// Checkbox state while a batch is live.
    var check: StepCheck? = nil
    /// Planned time from "pizza time", if this step carries one.
    var planned: Date? = nil

    var body: some View {
        let jade = highlight != nil
        let done = check?.done ?? false
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                StepMarker(number: step.number, jade: jade, check: check)
                if !isLast {
                    // The rail fills jade below every finished step.
                    Rectangle().fill(done ? Color.jade : Color.muted.opacity(0.3))
                        .frame(width: done ? 2 : 1).frame(maxHeight: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(step.text).font(.system(size: 16)).foregroundStyle(done ? Color.muted : Color.ink)
                if let note = step.note {
                    Label(note, systemImage: "lightbulb")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.muted)
                }
                if let planned { PlannedTime(date: planned) }
                if let highlight {
                    Text(highlight)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.jade)
                }
                if let t = step.timer {
                    TimerChip(step: step, timer: t, timers: timers, tint: jade ? .jade : .cobalt)
                        .padding(.top, 2)
                }
                if let tip {
                    ContainerTipCard(fit: tip, count: count).padding(.top, 4)
                }
            }
            .padding(.top, 3)
            .padding(.bottom, isLast ? 0 : 12)
            Spacer(minLength: 0)
        }
    }
}

/// Start / progress / done control for a timed step.
private struct TimerChip: View {
    let step: MethodStepModel
    let timer: StepTimer
    let timers: StepTimers
    let tint: Color

    @State private var confirmCancel = false
    @State private var started = 0

    var body: some View {
        if let running = timers.timer(for: step.id) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                runningChip(running, now: ctx.date)
            }
        } else {
            Button {
                timers.start(step)
                started += 1
            } label: {
                Label(timer.label, systemImage: "timer")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .foregroundStyle(tint)
                    .background(Capsule().strokeBorder(tint.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.start, trigger: started)
            .accessibilityLabel("Start \(timer.label) timer")
        }
    }

    private func runningChip(_ r: RunningTimer, now: Date) -> some View {
        let ready = r.isReady(at: now)
        let late = r.isPastLatest(at: now)
        return Button { confirmCancel = true } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(tint.opacity(0.2), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: r.progress(at: now))
                        .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if ready {
                        Image(systemName: late ? "exclamationmark" : "checkmark")
                            .font(.system(size: 10, weight: .bold))
                    }
                }
                .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(primary(r, now: now, ready: ready, late: late))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if let secondary = secondary(r, ready: ready, late: late) {
                        Text(secondary).font(.system(size: 12)).foregroundStyle(Color.muted)
                    }
                }
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.muted)
                    .padding(.leading, 4)
            }
            .foregroundStyle(late ? Color.orange : tint)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(tint.opacity(ready ? 0.16 : 0.08)))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: ready) { old, new in !old && new }
        .confirmationDialog("Stop this timer?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button(ready ? "Clear timer" : "Stop timer", role: .destructive) { timers.cancel(step.id) }
        }
    }

    private func primary(_ r: RunningTimer, now: Date, ready: Bool, late: Bool) -> String {
        if late { return "Past the window" }
        if ready { return r.latestAt == nil ? "Done" : "Ready now" }
        let left = r.readyAt.timeIntervalSince(now)
        if left >= 86400 { return "Ready \(r.readyAt.doughShort)" }
        let f = DateComponentsFormatter()
        f.allowedUnits = left >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        f.zeroFormattingBehavior = .pad
        return f.string(from: left) ?? ""
    }

    private func secondary(_ r: RunningTimer, ready: Bool, late: Bool) -> String? {
        if timers.isQuiet(step.id), !ready { return "Plan alerts cover this step" }
        if let latest = r.latestAt, !late {
            return ready ? "Use by \(latest.doughShort)" : "Window \(r.readyAt.doughShort) – \(latest.doughShort)"
        }
        return ready ? "Tap to clear" : nil
    }
}

/// What the container card needs: the recipe, plus the owner's tub size and a way to resize the pizza.
struct TubFit {
    let settings: DoughSettings
    @Binding var tubLitres: Double
    @Binding var diameterCm: Double
    /// False while a batch is live: its size is frozen.
    var canResize = true
}

/// Jade-tinted note under the fermentation step: container size and whether the balls fit the owner's tubs.
private struct ContainerTipCard: View {
    let fit: TubFit
    let count: Int

    var body: some View {
        let tip = DoughCalculator.containerTip(fit.settings)
        let ball = DoughCalculator.calculate(fit.settings).ballWeight
        let fits = DoughCalculator.fits(fit.settings, tubLitres: fit.tubLitres)
        let maxD = DoughCalculator.maxDiameter(fit.settings, tubLitres: fit.tubLitres)
        let tub = DoughCalculator.fmtLitres(fit.tubLitres)

        HStack(alignment: .top, spacing: 14) {
            TubDrawing(fill: ball / 1.05 / (fit.tubLitres * 1000), growth: DoughCalculator.tubGrowth(fit.settings), overflow: !fits)
                .frame(width: 46, height: 52)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Container size").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.jade)
                    Spacer()
                    Menu {
                        Picker("My tubs", selection: fit.$tubLitres) {
                            ForEach(DoughCalculator.tubSizes, id: \.self) { Text(DoughCalculator.fmtLitres($0)).tag($0) }
                        }
                    } label: {
                        Label("My tubs: \(tub)", systemImage: "chevron.up.chevron.down")
                            .labelStyle(.titleAndIcon)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .tint(.jade)
                }

                if fits {
                    Text("Fits your \(tub) tubs, one ball each. Lid on, lightly oiled.")
                        .font(.system(size: 14)).foregroundStyle(Color.ink)
                } else {
                    Text("Too big for your \(tub) tubs: this ball needs \(DoughCalculator.fmtLitres(tip.litresPerBall)).")
                        .font(.system(size: 14)).foregroundStyle(Color.ink)
                    if let maxD, fit.canResize {
                        Button {
                            withAnimation(.snappy) { fit.diameterCm = Double(maxD) }
                        } label: {
                            Text("Use \(maxD) cm instead")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .foregroundStyle(Color.surface)
                                .background(Capsule().fill(Color.jade))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if count > 1 {
                    Text(tip.shared(count: count)).font(.system(size: 13)).foregroundStyle(Color.muted)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.jade.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.jade.opacity(0.25)))
        .animation(.snappy, value: fit.tubLitres)
        .animation(.snappy, value: ball)
    }
}

/// Side view of a tub: jade dough at its starting level, dashed line where it will rise to (`DoughCalculator.tubGrowth(_:)`).
private struct TubDrawing: View {
    /// Dough volume / tub volume, before rising.
    let fill: Double
    /// How many times the ball's volume it will rise to.
    let growth: Double
    let overflow: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let tubH = h - 6
            ZStack(alignment: .bottom) {
                // dough
                UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8)
                    .fill(Color.jade.opacity(0.55))
                    .frame(width: w - 6, height: max(4, tubH * min(1, fill)))
                    .padding(.bottom, 3)
                // risen level
                let risen = tubH * min(1.15, fill * growth)
                Path { p in
                    p.move(to: CGPoint(x: 4, y: h - risen))
                    p.addLine(to: CGPoint(x: w - 4, y: h - risen))
                }
                .stroke(overflow ? Color.orange : Color.jade, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                // tub walls
                UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
                    .stroke(Color.ink.opacity(0.55), lineWidth: 1.5)
                    .frame(width: w, height: tubH)
                // lid
                Capsule().fill(Color.ink.opacity(0.55))
                    .frame(width: w + 4, height: 4)
                    .offset(y: -tubH - 2)
            }
            .frame(width: w, height: h, alignment: .bottom)
        }
        .animation(.snappy, value: fill)
        .accessibilityHidden(true)
    }
}

#Preview { ContentView() }
