import Foundation
import Observation
import UserNotifications

// MARK: - Batch

/// A dough that is actually being made: the recipe frozen at "Start batch", plus what has been ticked off.
struct Batch: Codable, Equatable {
    var settings: DoughSettings
    var startedAt: Date
    /// When the pizza should be on the table. Optional; drives the plan on the method rail.
    var eatAt: Date? = nil
    /// True once the owner has confirmed the plan and its alerts were scheduled.
    var alertsScheduled = false
    var checkedIngredients: Set<String> = []
    var completedSteps: Set<String> = []
    /// Its entry in the bake journal, written at "Start batch".
    var entryID: UUID? = nil

    var steps: [MethodStepModel] { DoughCalculator.instructions(settings) }
    var doneCount: Int { steps.filter { completedSteps.contains($0.id) }.count }

    /// Share of method steps ticked off. Checklist progress only: it says nothing about how far the dough has risen.
    var progress: Double {
        let steps = self.steps
        return steps.isEmpty ? 0 : Double(doneCount) / Double(steps.count)
    }

    var nextStep: MethodStepModel? { steps.first { !completedSteps.contains($0.id) } }

    /// Steps whose timer alerts would repeat a confirmed plan alert (ball-and-chill and take-out).
    var planCoveredStepIDs: Set<String> {
        guard alertsScheduled, let plan else { return [] }
        return Set(plan.milestones.filter { $0.kind == .chill || $0.kind == .takeOut }.compactMap(\.stepID))
    }

    var plan: BakePlan? {
        eatAt.map { BakePlan(steps: steps, eatAt: $0, notBefore: startedAt) }
    }

    enum Status: Equatable {
        /// A pizza time is set and mixing has not started yet.
        case planned(mixAt: Date)
        case inProgress(day: Int, of: Int)
    }

    func status(now: Date, calendar: Calendar = .current) -> Status {
        let plan = self.plan
        let untouched = completedSteps.isEmpty && checkedIngredients.isEmpty
        if let mix = plan?.mixAt, mix > now, untouched { return .planned(mixAt: mix) }

        // Count whole 24-hour days from mixing (planned mix time if it has passed, else Start batch),
        // so a 3-day cold ferment reads "day 1–3 of 3" rather than counting the calendar days it touches.
        var base = startedAt
        if let mix = plan?.mixAt, mix <= now { base = mix }
        let end = plan?.effectiveEatAt ?? startedAt.addingTimeInterval(BakePlan.idealDuration(steps))
        let total = max(1, Int((end.timeIntervalSince(base) / 86400).rounded()))
        var day = max(1, Int(floor(now.timeIntervalSince(base) / 86400)) + 1)
        // The hours before pizza time on the last day still belong to the last day.
        if now <= end { day = min(day, total) }
        return .inProgress(day: day, of: total)
    }

    func title(now: Date, calendar: Calendar = .current) -> String {
        switch status(now: now, calendar: calendar) {
        case .planned(let mixAt): "Batch planned · mix \(mixAt.planShort)"
        case .inProgress(_, 1): "Batch in progress"
        case .inProgress(let day, let total) where day > total: "Batch in progress · day \(day)"
        case .inProgress(let day, let total): "Batch in progress · day \(day) of \(total)"
        }
    }
}

/// The single remembered bake of earlier versions. Only read, to migrate it into the journal.
struct LastBake: Codable, Equatable {
    var settings: DoughSettings
    var note: String
    var date: Date
}

// MARK: - Plan from pizza time

/// Works backwards from the time the pizza should be eaten to clock times for the method.
/// Ranges use their midpoint (3 days for a 2–4 day cold ferment). If there is not enough time, the
/// other ranged steps drop to their minimums first, then the ferment shrinks: below its recommended
/// minimum the plan is `shortFerment` (allowed, milder flavour); only below a hard floor (24 h cold,
/// the recipe minimum for a room-temperature rise) is the plan `tooSoon`.
struct BakePlan: Equatable {
    struct Milestone: Identifiable, Equatable {
        enum Kind: String, CaseIterable { case mix, chill, takeOut, bake }
        let kind: Kind
        let title: String
        let body: String
        let date: Date
        /// The method step this time belongs to on the rail, if any.
        let stepID: String?
        var id: String { "plan-\(kind.rawValue)" }
    }

    /// Stretching, topping and baking the first pizza.
    static let bakeLead: TimeInterval = 30 * 60
    /// Allowance for a step without a timer.
    static let handsOn: TimeInterval = 5 * 60
    /// Shortest cold ferment the planner will schedule. Below the recipe's 2 days it still works, just milder.
    static let coldFermentFloor: TimeInterval = 24 * 3600

    let eatAt: Date
    /// The earliest possible pizza time if the batch starts at `notBefore` and ferments for the minimum.
    let earliestEat: Date
    let tooSoon: Bool
    /// The ferment is shorter than the recipe recommends, but long enough to work.
    let shortFerment: Bool
    /// Planned fermentation length.
    let fermentation: TimeInterval
    /// Planned start of every step, by step id.
    let stepStarts: [String: Date]
    let milestones: [Milestone]

    /// The pizza time the milestones are built for: `eatAt`, or the earliest possible when that is too soon.
    var effectiveEatAt: Date { tooSoon ? earliestEat : eatAt }
    var mixAt: Date { milestones.first { $0.kind == .mix }?.date ?? effectiveEatAt }
    var bakeAt: Date { effectiveEatAt.addingTimeInterval(-Self.bakeLead) }

    /// Times to print on the method rail, by step id.
    var railTimes: [String: Date] {
        Dictionary(milestones.compactMap { m in m.stepID.map { ($0, m.date) } }, uniquingKeysWith: { a, _ in a })
    }

    static func shortest(_ timer: StepTimer?) -> TimeInterval {
        timer?.min ?? handsOn
    }

    static func ideal(_ timer: StepTimer?) -> TimeInterval {
        guard let timer else { return handsOn }
        return timer.max.map { (timer.min + $0) / 2 } ?? timer.min
    }

    /// From first step to pizza on the table, at the ideal times.
    static func idealDuration(_ steps: [MethodStepModel]) -> TimeInterval {
        steps.reduce(bakeLead) { $0 + ideal($1.timer) }
    }

    /// A sensible first suggestion: the first 18:00 the dough can be ready for at its ideal times.
    static func suggestedEatAt(_ steps: [MethodStepModel], from now: Date, calendar: Calendar = .current) -> Date {
        let ready = now.addingTimeInterval(idealDuration(steps))
        let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: ready) ?? ready
        if evening >= ready { return evening }
        return calendar.date(byAdding: .day, value: 1, to: evening) ?? ready
    }

    init(steps: [MethodStepModel], eatAt: Date, notBefore: Date) {
        let fermentIndex = steps.firstIndex { $0.isFermentation }
        let fermentTimer = fermentIndex.flatMap { steps[$0].timer }
        let fIdeal = fermentIndex == nil ? 0 : Self.ideal(fermentTimer)
        let fMin = fermentIndex == nil ? 0 : (fermentTimer?.min ?? fIdeal)
        let cold = (fermentTimer?.min ?? 0) >= 86400
        let fFloor = cold ? min(fMin, Self.coldFermentFloor) : fMin
        func fixed(_ length: (StepTimer?) -> TimeInterval) -> TimeInterval {
            steps.enumerated().reduce(0.0) { $0 + ($1.offset == fermentIndex ? 0 : length($1.element.timer)) }
        }
        let fixedIdeal = fixed(Self.ideal), fixedMin = fixed(Self.shortest)
        let window = eatAt.timeIntervalSince(notBefore) - Self.bakeLead

        // Ideal everything if it fits; otherwise shorten the other steps first, then the ferment.
        let useIdealSteps = window - fixedIdeal >= fIdeal
        let fixedUsed = useIdealSteps ? fixedIdeal : fixedMin
        let available = window - fixedUsed
        let tooSoon = available < fFloor
        let ferment = min(fIdeal, max(available, fFloor))
        let earliest = notBefore.addingTimeInterval(fixedMin + fFloor + Self.bakeLead)
        let effective = tooSoon ? earliest : eatAt

        var cursor = effective.addingTimeInterval(-Self.bakeLead - fixedUsed - ferment)
        var starts: [String: Date] = [:]
        for (n, step) in steps.enumerated() {
            starts[step.id] = cursor
            cursor += n == fermentIndex ? ferment : (useIdealSteps ? Self.ideal(step.timer) : Self.shortest(step.timer))
        }

        let eatText = effective.planShort
        var ms: [Milestone] = []
        if let first = steps.first, let at = starts[first.id] {
            ms.append(Milestone(kind: .mix, title: "Start mixing",
                                body: "Mix the dough now for pizza at \(eatText).", date: at, stepID: first.id))
        }
        if let i = fermentIndex, let at = starts[steps[i].id] {
            ms.append(Milestone(kind: .chill, title: cold ? "Ball and chill" : "Shape and rise",
                                body: cold ? "Shape the balls and get them into the fridge." : "Shape the balls, cover and let them rise.",
                                date: at, stepID: steps[i].id))
            if cold {
                let next = i + 1 < steps.count ? steps[i + 1].id : nil
                ms.append(Milestone(kind: .takeOut, title: "Take out of the fridge",
                                    body: "Take the dough out so it is at room temperature for \(eatText).",
                                    date: at.addingTimeInterval(ferment), stepID: next))
            }
        }
        ms.append(Milestone(kind: .bake, title: "Stretch and bake",
                            body: "Stretch, top and bake. Pizza time is \(eatText).",
                            date: effective.addingTimeInterval(-Self.bakeLead), stepID: nil))

        self.eatAt = eatAt
        self.earliestEat = earliest
        self.tooSoon = tooSoon
        self.shortFerment = !tooSoon && ferment < fMin
        self.fermentation = ferment
        self.stepStarts = starts
        self.milestones = ms
    }
}

// MARK: - Store

/// The live batch and the bake journal, kept as one JSON value in UserDefaults (photos are files, see `PhotoStore`).
@Observable
final class BatchStore {
    struct Saved: Codable {
        var batch: Batch?
        var journal: [BakeEntry] = []
        /// True when the journal was built from an older version's single `lastBake`.
        var migrated = false

        private enum CodingKeys: String, CodingKey { case batch, journal, lastBake }

        init(batch: Batch?, journal: [BakeEntry]) {
            self.batch = batch
            self.journal = journal
        }

        /// Tolerant: a batch or entry that no longer decodes is dropped on its own, not with everything else.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            batch = try? c.decodeIfPresent(Batch.self, forKey: .batch)
            if c.contains(.journal) {
                journal = ((try? c.decode([Lossy<BakeEntry>].self, forKey: .journal)) ?? []).compactMap(\.value)
            } else if let old = try? c.decodeIfPresent(LastBake.self, forKey: .lastBake) {
                journal = [BakeEntry(date: old.date, settings: old.settings, note: old.note)]
                migrated = true
            }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(batch, forKey: .batch)
            try c.encode(journal, forKey: .journal)
        }
    }

    private(set) var batch: Batch?
    /// Finished bakes, newest first.
    private(set) var journal: [BakeEntry] = []
    /// The newest journal entry that is not the batch in progress.
    var lastBake: BakeEntry? { journal.first { $0.status != .baking } }

    @ObservationIgnored let photos: PhotoStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String

    init(defaults: UserDefaults = .standard, key: String = "batchStore", photos: PhotoStore = .shared) {
        self.defaults = defaults
        self.key = key
        self.photos = photos
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            batch = saved.batch
            journal = Self.sorted(saved.journal)
            let linked = linkLiveBatch()
            if saved.migrated || linked { save() }
        }
    }

    /// Makes sure a live batch has its journal entry (batches started before the journal kept every bake).
    private func linkLiveBatch() -> Bool {
        guard let b = batch, b.entryID.flatMap(self.entry) == nil else { return false }
        let new = BakeEntry(date: b.startedAt, settings: b.settings, startedAt: b.startedAt, status: .baking)
        journal = Self.sorted(journal + [new])
        batch?.entryID = new.id
        return true
    }

    private static func sorted(_ entries: [BakeEntry]) -> [BakeEntry] {
        entries.sorted { $0.date > $1.date }
    }

    /// Starts a batch and writes it to the journal straight away, so every bake's recipe is kept.
    func start(_ settings: DoughSettings, now: Date = Date()) {
        if batch != nil { end(keep: false, now: now) }
        let new = BakeEntry(date: now, settings: settings, startedAt: now, status: .baking)
        journal = Self.sorted(journal + [new])
        batch = Batch(settings: settings, startedAt: now, entryID: new.id)
        save()
    }

    func toggleIngredient(_ id: String) {
        guard batch != nil else { return }
        batch?.checkedIngredients.formSymmetricDifference([id])
        save()
    }

    func toggleStep(_ id: String) {
        guard batch != nil else { return }
        batch?.completedSteps.formSymmetricDifference([id])
        save()
    }

    /// Changing the pizza time invalidates confirmed alerts; the caller cancels the scheduled ones.
    func setEatAt(_ date: Date?) {
        guard batch != nil, batch?.eatAt != date else { return }
        batch?.eatAt = date
        batch?.alertsScheduled = false
        save()
    }

    func markAlertsScheduled() {
        guard batch != nil else { return }
        batch?.alertsScheduled = true
        save()
    }

    /// Ends the live batch. Its journal entry stays either way: with `keep` it is a finished bake with
    /// the review, without it is marked "Not baked" (the recipe is still remembered).
    @discardableResult
    func end(note: String = "", rating: Int? = nil, tags: [String] = [], photo: String? = nil,
             keep: Bool, now: Date = Date()) -> BakeEntry? {
        guard let batch else { return nil }
        var entry = batch.entryID.flatMap(self.entry)
            ?? BakeEntry(date: now, settings: batch.settings, startedAt: batch.startedAt)
        entry.date = now
        entry.settings = batch.settings
        entry.startedAt = entry.startedAt ?? batch.startedAt
        entry.status = keep ? .baked : .notBaked
        if keep {
            entry.rating = BakeEntry.validRating(rating)
            entry.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            entry.tags = tags
            if let photo { entry.photo = photo }
        }
        journal = Self.sorted(journal.filter { $0.id != entry.id } + [entry])
        self.batch = nil
        save()
        return entry
    }

    /// Ends the live batch from the "How did it go?" form; nil discards it.
    @discardableResult
    func end(draft: BakeDraft?, now: Date = Date()) -> BakeEntry? {
        guard batch != nil else { return nil }
        guard let draft else { return end(keep: false, now: now) }
        let photo = draft.newImage.flatMap { photos.save($0) }
        return end(note: draft.note, rating: draft.rating, tags: draft.tags, photo: photo, keep: true, now: now)
    }

    // MARK: Journal

    func entry(_ id: UUID) -> BakeEntry? { journal.first { $0.id == id } }

    func add(_ entry: BakeEntry) {
        journal = Self.sorted(journal.filter { $0.id != entry.id } + [entry])
        save()
    }

    /// Replaces the entry with the same id. A photo it no longer uses is removed from disk.
    func update(_ entry: BakeEntry) {
        guard let i = journal.firstIndex(where: { $0.id == entry.id }) else { return }
        if let old = journal[i].photo, old != entry.photo { photos.delete(old) }
        journal[i] = entry
        journal = Self.sorted(journal)
        save()
    }

    /// Applies an edited form to an entry, storing a newly picked photo.
    func update(_ id: UUID, with draft: BakeDraft) {
        guard var entry = entry(id) else { return }
        entry.rating = BakeEntry.validRating(draft.rating)
        entry.tags = draft.tags
        entry.note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.photo = draft.newImage.flatMap { photos.save($0) } ?? draft.photo
        update(entry)
    }

    /// The live batch's entry cannot be deleted; end the batch first.
    func delete(_ id: UUID) {
        guard batch?.entryID != id, let i = journal.firstIndex(where: { $0.id == id }) else { return }
        if let photo = journal[i].photo { photos.delete(photo) }
        journal.remove(at: i)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(Saved(batch: batch, journal: journal)) {
            defaults.set(data, forKey: key)
        }
    }
}

// MARK: - Plan alerts

enum PlanAlerts {
    static var allIDs: [String] { BakePlan.Milestone.Kind.allCases.map { "plan-\($0.rawValue)" } }

    /// Milestones that can still be announced.
    static func pending(_ plan: BakePlan, now: Date) -> [BakePlan.Milestone] {
        plan.milestones.filter { $0.date.timeIntervalSince(now) > 60 }
    }

    static func triggerComponents(for date: Date, calendar: Calendar = .current) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }

    /// Asks for permission and replaces any earlier plan alerts. Returns false if notifications are not allowed.
    static func schedule(_ plan: BakePlan, now: Date = Date()) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return false }
        cancel()
        for m in pending(plan, now: now) {
            let content = UNMutableNotificationContent()
            content.title = m.title
            content.body = m.body
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents(for: m.date), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: m.id, content: content, trigger: trigger))
        }
        return true
    }

    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: allIDs)
        center.removeDeliveredNotifications(withIdentifiers: allIDs)
    }
}

// MARK: - Bottom bar and keep-awake logic

/// What the bar at the bottom of the screen shows.
enum BarContent: Equatable {
    case timer(RunningTimer)
    case step(MethodStepModel, of: Int)
    case allDone

    /// A counting timer wins (the soonest one); then the next unchecked step; then a finished timer that was never cleared.
    static func resolve(batch: Batch?, running: [RunningTimer], now: Date) -> BarContent? {
        if let counting = running.filter({ !$0.isReady(at: now) }).min(by: { $0.readyAt < $1.readyAt }) {
            return .timer(counting)
        }
        if let batch {
            if let next = batch.nextStep { return .step(next, of: batch.steps.count) }
            return .allDone
        }
        return running.min { $0.readyAt < $1.readyAt }.map { .timer($0) }
    }
}

enum KeepAwake {
    /// Only short timers (mixing, resting a few minutes) keep the screen on.
    static let shortLimit: TimeInterval = 15 * 60

    /// Until when the screen should stay awake, or nil if no short timer is counting.
    static func until(_ running: [RunningTimer], now: Date) -> Date? {
        running
            .filter { $0.readyAt.timeIntervalSince($0.start) <= shortLimit && !$0.isReady(at: now) }
            .map(\.readyAt)
            .max()
    }
}

extension Date {
    /// Like `doughShort`, but adds the date when it is a week or more away, where a weekday alone is ambiguous.
    var planShort: String {
        guard abs(timeIntervalSinceNow) >= 6 * 86400 else { return doughShort }
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("EEEdMMMHHmm")
        return f.string(from: self)
    }
}
