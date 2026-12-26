import SwiftUI

// MARK: - Checkboxes

/// A round porcelain checkbox: fills jade with a bouncing checkmark.
struct CheckCircle: View {
    let checked: Bool
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle().fill(checked ? Color.jade : Color.surface)
            Circle().strokeBorder(checked ? Color.jade : Color.cobalt.opacity(0.45), lineWidth: 1.5)
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.45, weight: .bold))
                .foregroundStyle(Color.surface)
                .opacity(checked ? 1 : 0)
                .symbolEffect(.bounce, value: checked)
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: checked)
        .sensoryFeedback(.success, trigger: checked) { old, new in !old && new }
    }
}

/// Turns an ingredient row into a big checkbox row while a batch is live.
private struct IngredientCheck: ViewModifier {
    let store: BatchStore
    let id: String

    func body(content: Content) -> some View {
        if let batch = store.batch {
            let checked = batch.checkedIngredients.contains(id)
            Button { store.toggleIngredient(id) } label: {
                HStack(spacing: 12) {
                    CheckCircle(checked: checked)
                    content.opacity(checked ? 0.45 : 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(checked ? "Weighed" : "Not weighed")
        } else {
            content
        }
    }
}

extension View {
    func ingredientCheck(_ store: BatchStore, id: String) -> some View {
        modifier(IngredientCheck(store: store, id: id))
    }
}

/// Batch state of one method step, handed to the step row.
struct StepCheck {
    let done: Bool
    let current: Bool
    let toggle: () -> Void
}

/// The numbered circle on the method rail. During a batch it is a checkbox.
struct StepMarker: View {
    let number: Int
    /// The fermentation step is painted jade.
    let jade: Bool
    var check: StepCheck? = nil

    var body: some View {
        if let check {
            Button(action: check.toggle) {
                face(done: check.done, current: check.current, size: 30)
                    .padding(9)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(-9)
            .sensoryFeedback(.success, trigger: check.done) { old, new in !old && new }
            .accessibilityLabel("Step \(number)")
            .accessibilityValue(check.done ? "Done" : "Not done")
        } else {
            face(done: false, current: false, size: 26)
        }
    }

    private func face(done: Bool, current: Bool, size: CGFloat) -> some View {
        let filled = jade || done
        return ZStack {
            Circle().fill(filled ? Color.jade : Color.surface)
            Circle().strokeBorder(filled ? Color.jade : Color.cobalt.opacity(current ? 1 : 0.4), lineWidth: current ? 2 : 1)
            Text("\(number)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(filled ? Color.surface : Color.cobalt)
                .opacity(done ? 0 : 1)
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.surface)
                .opacity(done ? 1 : 0)
                .symbolEffect(.bounce, value: done)
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: done)
    }
}

/// Planned weekday and clock time shown on a method step.
struct PlannedTime: View {
    let date: Date

    var body: some View {
        Label(date.planShort, systemImage: "calendar")
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.jade)
            .accessibilityLabel("Planned for \(date.planShort)")
    }
}

/// Last row of the rail when a pizza time is set.
struct PizzaTimeRow: View {
    let plan: BakePlan
    let done: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(done ? Color.jade : Color.surface)
                Circle().strokeBorder(Color.jade, lineWidth: 1.5)
                Image(systemName: "fork.knife")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(done ? Color.surface : Color.jade)
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text("Pizza time").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink)
                Text("Stretch and bake from \(plan.bakeAt.planShort), eat at \(plan.effectiveEatAt.planShort)")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.muted)
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Start, banner, end

struct StartBatchButton: View {
    let action: () -> Void
    @State private var started = 0

    var body: some View {
        Button {
            started += 1
            withAnimation(.snappy) { action() }
        } label: {
            Label("Start batch", systemImage: "checklist")
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(Color.surface)
                .background(Capsule().fill(Color.jade))
        }
        .sensoryFeedback(.start, trigger: started)
        .accessibilityHint("Freezes this recipe and turns it into a checklist")
    }
}

/// Jade card shown while a batch is live: status, pizza-time planning and End batch.
struct BatchBanner: View {
    let store: BatchStore
    let batch: Batch
    let timers: StepTimers
    @Binding var showEnd: Bool

    @State private var showPlan = false

    var body: some View {
        let now = Date()
        let plan = batch.plan
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(batch.title(now: now))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.jade)
                Text(summary)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.muted)
            }

            Divider()
            planRow(plan, now: now)
            Divider()

            HStack(alignment: .center, spacing: 12) {
                Text("Recipe and method are frozen for this batch. The sliders above edit a draft for next time.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                Button { showEnd = true } label: {
                    Text("End batch")
                        .font(.system(size: 14, weight: .semibold))
                        .fixedSize()
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .foregroundStyle(Color.jade)
                        .background(Capsule().strokeBorder(Color.jade.opacity(0.6), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.jade.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.jade.opacity(0.3)))
        .tint(.jade)
        .sheet(isPresented: $showEnd) {
            EndBatchSheet { note, keep in
                PlanAlerts.cancel()
                for id in Array(timers.running.keys) { timers.cancel(id) }
                withAnimation(.snappy) { store.end(note: note, keep: keep) }
            }
        }
        .sheet(isPresented: $showPlan) {
            if let plan {
                PlanConfirmSheet(plan: plan) { store.markAlertsScheduled() }
            }
        }
    }

    private var summary: String {
        let s = batch.settings
        let label = DoughCalculator.calculate(s).label.lowercased()
        return "\(s.count) × \(Int(s.diameterCm)) cm \(label) · started \(batch.startedAt.planShort) · \(batch.doneCount) of \(batch.steps.count) steps"
    }

    private func setEatAt(_ date: Date?) {
        guard date != batch.eatAt else { return }
        store.setEatAt(date)
        PlanAlerts.cancel()
    }

    @ViewBuilder
    private func planRow(_ plan: BakePlan?, now: Date) -> some View {
        if let plan, let eatAt = batch.eatAt {
            HStack {
                DatePicker("Pizza time",
                           selection: Binding(get: { eatAt }, set: { setEatAt($0) }),
                           in: batch.startedAt...,
                           displayedComponents: [.date, .hourAndMinute])
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Button { withAnimation(.snappy) { setEatAt(nil) } } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.muted)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove pizza time")
            }
            if plan.tooSoon {
                Label("Not enough time for this dough. The earliest pizza time is \(plan.earliestEat.planShort).",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.orange)
                pill("Use \(plan.earliestEat.planShort)", filled: true) {
                    withAnimation(.snappy) { setEatAt(plan.earliestEat) }
                }
            } else {
                if plan.shortFerment {
                    Label("Shorter ferment than the recipe's 2–4 days (\(Self.duration(plan.fermentation)) in the fridge). It works; the flavour is milder.",
                          systemImage: "info.circle.fill")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.muted)
                }
                planActions
            }
        } else {
            planButton(now: now)
        }
    }

    private static func duration(_ t: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.day, .hour]
        f.unitsStyle = .short
        return f.string(from: t) ?? ""
    }

    @ViewBuilder
    private var planActions: some View {
            if batch.alertsScheduled {
                HStack {
                    Label("Alerts are set", systemImage: "bell.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.jade)
                    Spacer()
                    pill("See times", filled: false) { showPlan = true }
                }
            } else {
                pill("Review times and set alerts", filled: true) { showPlan = true }
            }
    }

    private func planButton(now: Date) -> some View {
            Button {
                withAnimation(.snappy) { setEatAt(BakePlan.suggestedEatAt(batch.steps, from: now)) }
            } label: {
                Label("Plan from pizza time", systemImage: "calendar.badge.clock")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.jade)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
    }

    private func pill(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(filled ? Color.surface : Color.jade)
                .background {
                    if filled { Capsule().fill(Color.jade) } else { Capsule().strokeBorder(Color.jade.opacity(0.6), lineWidth: 1) }
                }
        }
        .buttonStyle(.plain)
    }
}

/// Lists the planned times; nothing is scheduled until the owner confirms here.
struct PlanConfirmSheet: View {
    let plan: BakePlan
    let onScheduled: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var denied = false
    @State private var working = false

    var body: some View {
        let now = Date()
        let pending = PlanAlerts.pending(plan, now: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your plan")
                        .font(.system(size: 26, weight: .semibold, design: .serif))
                        .foregroundStyle(Color.ink)
                    Text("Pizza at \(plan.effectiveEatAt.planShort), with about \(Self.duration(plan.fermentation)) of fermentation. These are estimates: check the dough, not just the clock.")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.muted)
                }

                VStack(spacing: 0) {
                    ForEach(Array(plan.milestones.enumerated()), id: \.element.id) { n, m in
                        if n > 0 { Divider() }
                        let passed = !pending.contains(m)
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.title).font(.system(size: 16)).foregroundStyle(Color.ink)
                                if passed {
                                    Text("Already passed, no alert").font(.system(size: 12)).foregroundStyle(Color.muted)
                                }
                            }
                            Spacer()
                            Text(m.date.planShort)
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(passed ? Color.muted : Color.jade)
                        }
                        .padding(.vertical, 12)
                        .opacity(passed ? 0.6 : 1)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 16)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.surface))

                if denied {
                    Text("Notifications are turned off for Dough. Allow them in Settings to get these alerts.")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.orange)
                }

                VStack(spacing: 10) {
                    Button {
                        working = true
                        Task {
                            let ok = await PlanAlerts.schedule(plan)
                            working = false
                            if ok { onScheduled(); dismiss() } else { denied = true }
                        }
                    } label: {
                        Text(pending.isEmpty ? "No alerts left to set" : "Set \(pending.count) alert\(pending.count == 1 ? "" : "s")")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Color.surface)
                            .background(Capsule().fill(Color.jade.opacity(pending.isEmpty ? 0.4 : 1)))
                    }
                    .disabled(pending.isEmpty || working)

                    Button("Not now") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Color.muted)
                }
            }
            .padding(24)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.bg)
    }

    static func duration(_ t: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.allowedUnits = t >= 86400 ? [.day, .hour] : [.hour, .minute]
        f.unitsStyle = .full
        f.maximumUnitCount = 2
        return f.string(from: t) ?? ""
    }
}

/// End batch: an optional note, then keep it as the last bake or throw it away.
struct EndBatchSheet: View {
    /// (note, keep as last bake)
    let onEnd: (String, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("End batch")
                    .font(.system(size: 26, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.ink)
                Text("Timers and alerts for this batch are cleared. The recipe is kept as your last bake.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.muted)
            }

            TextField("A note for next time (optional)", text: $note, axis: .vertical)
                .lineLimit(2...4)
                .font(.system(size: 16))
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.surface))

            VStack(spacing: 10) {
                Button {
                    onEnd(note, true)
                    dismiss()
                } label: {
                    Text("End and save as last bake")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Color.surface)
                        .background(Capsule().fill(Color.jade))
                }
                Button("Discard this batch", role: .destructive) {
                    onEnd("", false)
                    dismiss()
                }
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                Button("Keep going") { dismiss() }
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .presentationDetents([.medium])
        .presentationBackground(Color.bg)
    }
}

// MARK: - Last bake

struct LastBakeRow: View {
    let bake: LastBake
    let makeAgain: () -> Void
    @State private var loaded = 0

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Last bake · \(bake.date.formatted(.dateTime.day().month()))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.muted)
                Text(summary)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.ink)
                if !bake.note.isEmpty {
                    Text("“\(bake.note)”")
                        .font(.system(size: 15, design: .serif))
                        .italic()
                        .foregroundStyle(Color.ink.opacity(0.8))
                }
            }
            Spacer(minLength: 8)
            Button {
                loaded += 1
                withAnimation(.snappy) { makeAgain() }
            } label: {
                Text("Make again")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .foregroundStyle(Color.cobalt)
                    .background(Capsule().strokeBorder(Color.cobalt, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: loaded)
            .accessibilityHint("Loads these settings into the calculator")
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.surface))
    }

    private var summary: String {
        let s = bake.settings
        return "\(s.count) × \(Int(s.diameterCm)) cm · \(DoughCalculator.calculate(s).label.lowercased())"
    }
}

// MARK: - Bottom bar

/// Sits above the home indicator: the soonest running timer, or the next unchecked step of the batch.
struct BatchBar: View {
    let store: BatchStore
    let timers: StepTimers
    /// Scroll to this step id.
    let reveal: (String) -> Void
    @Binding var showEnd: Bool

    var body: some View {
        if timers.running.isEmpty {
            bar(now: Date())
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in bar(now: ctx.date) }
        }
    }

    @ViewBuilder
    private func bar(now: Date) -> some View {
        if let content = BarContent.resolve(batch: store.batch, running: Array(timers.running.values), now: now) {
            HStack(spacing: 12) {
                switch content {
                case .timer(let t):
                    timerRow(t, now: now)
                case .step(let step, let total):
                    stepRow(step, total: total)
                case .allDone:
                    doneRow
                }
            }
            .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.surface))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.jade.opacity(0.35)))
            .shadow(color: Color.black.opacity(0.12), radius: 14, y: 4)
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func timerRow(_ t: RunningTimer, now: Date) -> some View {
        let ready = t.isReady(at: now)
        let late = t.isPastLatest(at: now)
        return Button { reveal(t.stepID) } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Color.jade.opacity(0.2), lineWidth: 3.5)
                    Circle()
                        .trim(from: 0, to: t.progress(at: now))
                        .stroke(late ? Color.orange : Color.jade, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "timer").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.jade)
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.stepText)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.muted)
                        .lineLimit(1)
                    Text(Self.countdown(t, now: now, ready: ready, late: late))
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(late ? Color.orange : Color.ink)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.muted)
                    .padding(.trailing, 8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the step")
    }

    private func stepRow(_ step: MethodStepModel, total: Int) -> some View {
        HStack(spacing: 12) {
            Button { reveal(step.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next · step \(step.number) of \(total)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.jade)
                    Text(step.text)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the step")

            Button { withAnimation(.snappy) { store.toggleStep(step.id) } } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.surface)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Color.jade))
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: store.batch?.doneCount ?? 0) { old, new in new > old }
            .accessibilityLabel("Mark step \(step.number) done")
        }
    }

    private var doneRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("All steps done")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Text("Enjoy the pizza").font(.system(size: 13)).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            Button { showEnd = true } label: {
                Text("End batch")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 16).frame(height: 44)
                    .foregroundStyle(Color.surface)
                    .background(Capsule().fill(Color.jade))
            }
            .buttonStyle(.plain)
        }
    }

    static func countdown(_ t: RunningTimer, now: Date, ready: Bool, late: Bool) -> String {
        if late { return "Past the window" }
        if ready { return t.latestAt.map { "Ready now · use by \($0.doughShort)" } ?? "Done" }
        let left = t.readyAt.timeIntervalSince(now)
        if left >= 86400 { return "Ready \(t.readyAt.doughShort)" }
        let f = DateComponentsFormatter()
        f.allowedUnits = left >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        f.zeroFormattingBehavior = .pad
        return f.string(from: left) ?? ""
    }
}

// MARK: - Keep awake

/// Keeps the screen on while a short timer counts (floury hands), and lets it sleep again otherwise.
private struct KeepAwakeModifier: ViewModifier {
    let timers: StepTimers
    @Environment(\.scenePhase) private var phase

    private struct Key: Equatable {
        let running: [String: RunningTimer]
        let active: Bool
    }

    func body(content: Content) -> some View {
        content
            .task(id: Key(running: timers.running, active: phase == .active)) {
                guard phase == .active else {
                    UIApplication.shared.isIdleTimerDisabled = false
                    return
                }
                while !Task.isCancelled {
                    let until = KeepAwake.until(Array(timers.running.values), now: Date())
                    UIApplication.shared.isIdleTimerDisabled = until != nil
                    guard let until else { return }
                    try? await Task.sleep(for: .seconds(max(0.5, until.timeIntervalSinceNow + 0.5)))
                }
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

extension View {
    func keepAwake(during timers: StepTimers) -> some View {
        modifier(KeepAwakeModifier(timers: timers))
    }
}
