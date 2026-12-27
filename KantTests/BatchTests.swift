import XCTest
@testable import Kant

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private let m = 60.0, h = 3600.0, d = 86400.0

final class BakePlanTests: XCTestCase {
    private let regular = DoughCalculator.instructions(DoughSettings())

    /// The steps the plan was written against; fails loudly if the method changes shape.
    private func fixed(_ steps: [MethodStepModel]) -> TimeInterval {
        steps.filter { !$0.isFermentation }.reduce(0) { $0 + BakePlan.ideal($1.timer) }
    }

    func testIdealUsesMidpointOfRanges() {
        XCTAssertEqual(BakePlan.ideal(StepTimer(min: 2 * d, max: 4 * d)), 3 * d)
        XCTAssertEqual(BakePlan.ideal(StepTimer(min: 10 * m)), 10 * m)
        XCTAssertEqual(BakePlan.ideal(nil), BakePlan.handsOn)
    }

    func testWorksBackwardsFromPizzaTimeWithThreeDayFerment() {
        let eat = date(26, 18)
        let plan = BakePlan(steps: regular, eatAt: eat, notBefore: date(20, 9))
        XCTAssertFalse(plan.tooSoon)
        XCTAssertEqual(plan.fermentation, 3 * d)
        XCTAssertEqual(plan.milestones.map(\.kind), [.mix, .chill, .takeOut, .bake])

        let bake = plan.milestones.last!.date
        XCTAssertEqual(bake, eat.addingTimeInterval(-BakePlan.bakeLead))
        XCTAssertEqual(plan.mixAt, bake.addingTimeInterval(-(fixed(regular) + 3 * d)))

        let chill = plan.milestones.first { $0.kind == .chill }!
        let takeOut = plan.milestones.first { $0.kind == .takeOut }!
        XCTAssertEqual(takeOut.date.timeIntervalSince(chill.date), 3 * d)
        // Whatever follows the fridge must fit between taking the dough out and baking.
        let fermentIndex = regular.firstIndex { $0.isFermentation }!
        let after = regular[(fermentIndex + 1)...].reduce(0) { $0 + BakePlan.ideal($1.timer) }
        XCTAssertEqual(bake.timeIntervalSince(takeOut.date), after, accuracy: 0.001)
        XCTAssertEqual(chill.stepID, regular[fermentIndex].id)
        XCTAssertEqual(plan.railTimes[regular[0].id], plan.mixAt)
        // Milestones are in time order.
        XCTAssertEqual(plan.milestones.map(\.date), plan.milestones.map(\.date).sorted())
    }

    func testShortensFermentWhenThereIsLessThanTheIdealTime() {
        let start = date(20, 9)
        let eat = start.addingTimeInterval(fixed(regular) + 2.5 * d + BakePlan.bakeLead)
        let plan = BakePlan(steps: regular, eatAt: eat, notBefore: start)
        XCTAssertFalse(plan.tooSoon)
        XCTAssertFalse(plan.shortFerment)
        // The rest and room-temperature steps drop to their minimums first, so the ferment gets the time they free up.
        let freed = fixed(regular) - regular.filter { !$0.isFermentation }.reduce(0) { $0 + BakePlan.shortest($1.timer) }
        XCTAssertEqual(plan.fermentation, 2.5 * d + freed, accuracy: 0.001)
        XCTAssertEqual(plan.mixAt.timeIntervalSince(start), 0, accuracy: 0.001)
    }

    func testTooSoonFallsBackToEarliestPizzaTime() {
        let start = date(20, 9)
        let plan = BakePlan(steps: regular, eatAt: date(21, 9), notBefore: start)
        XCTAssertTrue(plan.tooSoon)
        XCTAssertEqual(plan.fermentation, BakePlan.coldFermentFloor)
        let fixedMin = regular.filter { !$0.isFermentation }.reduce(0) { $0 + BakePlan.shortest($1.timer) }
        XCTAssertEqual(plan.earliestEat, start.addingTimeInterval(fixedMin + BakePlan.coldFermentFloor + BakePlan.bakeLead))
        XCTAssertEqual(plan.effectiveEatAt, plan.earliestEat)
        XCTAssertEqual(plan.mixAt.timeIntervalSince(start), 0, accuracy: 0.001)
    }

    func testGlutenFreePlanIsSameDayWithoutFridge() {
        var s = DoughSettings(); s.glutenFree = true
        let steps = DoughCalculator.instructions(s)
        let plan = BakePlan(steps: steps, eatAt: date(20, 18), notBefore: date(20, 9))
        XCTAssertFalse(plan.tooSoon)
        XCTAssertFalse(plan.milestones.contains { $0.kind == .takeOut })
        XCTAssertEqual(plan.milestones.first { $0.kind == .chill }?.title, "Shape and rise")
        XCTAssertEqual(plan.fermentation, 1.5 * h)
        XCTAssertTrue(utc.isDate(plan.mixAt, inSameDayAs: date(20, 18)))
    }

    func testSuggestedPizzaTimeIsFirstPossibleEvening() {
        let now = date(20, 9)
        let eat = BakePlan.suggestedEatAt(regular, from: now, calendar: utc)
        XCTAssertEqual(utc.component(.hour, from: eat), 18)
        XCTAssertEqual(utc.component(.minute, from: eat), 0)
        let ready = now.addingTimeInterval(BakePlan.idealDuration(regular))
        XCTAssertGreaterThanOrEqual(eat, ready)
        XCTAssertLessThan(eat.timeIntervalSince(ready), d)
        XCTAssertFalse(BakePlan(steps: regular, eatAt: eat, notBefore: now).tooSoon)
    }

    func testOnlyFutureMilestonesGetAlerts() {
        let plan = BakePlan(steps: regular, eatAt: date(26, 18), notBefore: date(20, 9))
        let takeOut = plan.milestones.first { $0.kind == .takeOut }!.date
        let pending = PlanAlerts.pending(plan, now: takeOut.addingTimeInterval(-10 * m))
        XCTAssertEqual(pending.map(\.kind), [.takeOut, .bake])
        XCTAssertEqual(pending.map(\.id), ["plan-takeOut", "plan-bake"])
        XCTAssertTrue(Set(PlanAlerts.allIDs).isSuperset(of: plan.milestones.map(\.id)))

        let c = PlanAlerts.triggerComponents(for: date(26, 17, 30), calendar: utc)
        XCTAssertEqual([c.year, c.month, c.day, c.hour, c.minute], [2026, 12, 26, 17, 30])
    }
}

final class BatchTests: XCTestCase {
    func testProgressAndNextStepFollowTheChecklist() {
        var b = Batch(settings: DoughSettings(), startedAt: date(20, 9))
        let steps = b.steps
        XCTAssertEqual(b.progress, 0)
        XCTAssertEqual(b.nextStep?.id, steps[0].id)

        b.completedSteps = [steps[0].id, steps[2].id, "not-a-step"]
        XCTAssertEqual(b.doneCount, 2)
        XCTAssertEqual(b.progress, 2 / Double(steps.count), accuracy: 0.0001)
        XCTAssertEqual(b.nextStep?.id, steps[1].id)

        b.completedSteps = Set(steps.map(\.id))
        XCTAssertEqual(b.progress, 1)
        XCTAssertNil(b.nextStep)
    }

    func testDayCounterWithoutPizzaTime() {
        let start = date(20, 19)
        let b = Batch(settings: DoughSettings(), startedAt: start)
        // Ideal method ≈ 3 days in the fridge plus a few hours: a 3-day batch.
        XCTAssertEqual(b.status(now: date(20, 20), calendar: utc), .inProgress(day: 1, of: 3))
        XCTAssertEqual(b.status(now: date(21, 18), calendar: utc), .inProgress(day: 1, of: 3))
        XCTAssertEqual(b.status(now: date(21, 20), calendar: utc), .inProgress(day: 2, of: 3))
        XCTAssertEqual(b.title(now: date(22, 20), calendar: utc), "Batch in progress · day 3 of 3")
        XCTAssertEqual(b.title(now: date(29, 20), calendar: utc), "Batch in progress · day 10")
    }

    func testDayCounterFollowsThePlan() {
        var b = Batch(settings: DoughSettings(), startedAt: date(20, 9))
        b.eatAt = date(26, 18)
        let mix = b.plan!.mixAt
        XCTAssertTrue(utc.isDate(mix, inSameDayAs: date(23, 12)))
        // Planned ahead: nothing to do yet.
        XCTAssertEqual(b.status(now: date(21, 12), calendar: utc), .planned(mixAt: mix))
        // Mixed on the 23rd for pizza on the 26th: a 3-day cold ferment reads "of 3", not "of 4".
        XCTAssertEqual(b.status(now: mix.addingTimeInterval(3600), calendar: utc), .inProgress(day: 1, of: 3))
        XCTAssertEqual(b.status(now: mix.addingTimeInterval(86400 + 3600), calendar: utc), .inProgress(day: 2, of: 3))
        XCTAssertEqual(b.status(now: date(26, 12), calendar: utc), .inProgress(day: 3, of: 3))
        // Started early anyway: counts from Start batch (20th 09:00 → 26th 18:00 ≈ 6 days).
        b.completedSteps = [b.steps[0].id]
        XCTAssertEqual(b.status(now: date(21, 12), calendar: utc), .inProgress(day: 2, of: 6))
    }

    func testPlanAlertsSilenceFridgeAndTakeOutTimers() {
        var b = Batch(settings: DoughSettings(), startedAt: date(20, 9))
        b.eatAt = date(26, 18)
        XCTAssertTrue(b.planCoveredStepIDs.isEmpty, "no plan alerts confirmed yet")
        b.alertsScheduled = true
        let fridge = b.steps.first(where: \.isFermentation)!.id
        let roomTemp = b.steps[b.steps.firstIndex(where: \.isFermentation)! + 1].id
        XCTAssertEqual(b.planCoveredStepIDs, [fridge, roomTemp])
        // Short mixing timers keep their own alerts.
        XCTAssertFalse(b.planCoveredStepIDs.contains(b.steps[2].id))
    }

    func testGlutenFreeBatchIsASingleDay() {
        var s = DoughSettings(); s.glutenFree = true
        let b = Batch(settings: s, startedAt: date(20, 9))
        XCTAssertEqual(b.title(now: date(20, 10), calendar: utc), "Batch in progress")
    }
}

final class BatchStoreTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        suite = "BatchStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testBatchIsFrozenAndSurvivesRelaunch() {
        let store = BatchStore(defaults: defaults)
        XCTAssertNil(store.batch)
        var settings = DoughSettings(diameterCm: 36, count: 4)
        store.start(settings, now: date(20, 9))
        settings.diameterCm = 50 // the calculator moves on; the batch does not
        let step = store.batch!.steps[0].id
        store.toggleIngredient("Water")
        store.toggleIngredient("Salt")
        store.toggleIngredient("Salt")
        store.toggleStep(step)
        store.setEatAt(date(26, 18))
        store.markAlertsScheduled()

        let reloaded = BatchStore(defaults: defaults)
        XCTAssertEqual(reloaded.batch, store.batch)
        XCTAssertEqual(reloaded.batch?.settings, DoughSettings(diameterCm: 36, count: 4))
        XCTAssertEqual(reloaded.batch?.checkedIngredients, ["Water"])
        XCTAssertEqual(reloaded.batch?.completedSteps, [step])
        XCTAssertEqual(reloaded.batch?.eatAt, date(26, 18))
        XCTAssertEqual(reloaded.batch?.alertsScheduled, true)
    }

    func testChangingPizzaTimeNeedsNewConfirmation() {
        let store = BatchStore(defaults: defaults)
        store.start(DoughSettings(), now: date(20, 9))
        store.setEatAt(date(26, 18))
        store.markAlertsScheduled()
        store.setEatAt(date(26, 18)) // unchanged
        XCTAssertEqual(store.batch?.alertsScheduled, true)
        store.setEatAt(date(26, 19))
        XCTAssertEqual(store.batch?.alertsScheduled, false)
    }

    func testEndingAddsToTheJournal() {
        let store = BatchStore(defaults: defaults)
        store.start(DoughSettings(diameterCm: 36), now: date(20, 9))
        store.end(note: "  Easy to stretch after three days \n", keep: true, now: date(23, 20))
        XCTAssertNil(store.batch)
        XCTAssertEqual(store.lastBake?.settings, DoughSettings(diameterCm: 36))
        XCTAssertEqual(store.lastBake?.note, "Easy to stretch after three days")
        XCTAssertEqual(store.lastBake?.date, date(23, 20))

        // A batch stopped without baking stays in the journal, marked Not baked.
        store.start(DoughSettings(diameterCm: 30), now: date(24, 9))
        store.end(note: "", keep: false, now: date(24, 10))
        XCTAssertEqual(store.journal.count, 2)
        XCTAssertEqual(store.journal.first?.status, .notBaked)
        XCTAssertEqual(store.journal.first?.settings.diameterCm, 30)

        // A kept one becomes the newest entry; the older ones stay.
        store.start(DoughSettings(diameterCm: 32), now: date(25, 9))
        store.end(note: "", keep: true, now: date(25, 10))
        let reloaded = BatchStore(defaults: defaults)
        XCTAssertEqual(reloaded.journal.map(\.settings.diameterCm), [32, 30, 36])
        XCTAssertEqual(reloaded.lastBake?.settings.diameterCm, 32)
        XCTAssertNil(reloaded.batch)
    }

    func testEveryBatchIsInTheJournalFromTheStart() {
        let defaults = UserDefaults(suiteName: "kant-tests-\(UUID())")!
        let store = BatchStore(defaults: defaults)
        let s = DoughSettings(diameterCm: 34, count: 4, yeast: .instant, oven: .home, hydrationOverride: 64, ovenMaxC: 290)
        store.start(s, now: date(20, 19))

        XCTAssertEqual(store.journal.count, 1)
        let live = store.journal[0]
        XCTAssertEqual(live.status, .baking)
        XCTAssertEqual(live.settings, s)
        XCTAssertEqual(store.batch?.entryID, live.id)
        XCTAssertNil(store.lastBake, "the batch in progress is not the last bake")

        // It cannot be deleted while it is live, and it survives a restart.
        store.delete(live.id)
        XCTAssertEqual(BatchStore(defaults: defaults).journal.map(\.id), [live.id])

        // Ending it fills in the same entry instead of adding a second one.
        let ended = store.end(note: "Great", rating: 5, keep: true, now: date(23, 18))
        XCTAssertEqual(store.journal.count, 1)
        XCTAssertEqual(ended?.id, live.id)
        XCTAssertEqual(ended?.status, .baked)
        XCTAssertEqual(ended?.startedAt, date(20, 19))
        XCTAssertEqual(ended?.doughAge, "2 days 23 h")
        XCTAssertEqual(store.lastBake?.rating, 5)
    }

    func testALiveBatchFromAnOlderVersionGetsItsEntry() throws {
        let defaults = UserDefaults(suiteName: "kant-tests-\(UUID())")!
        let old = BatchStore.Saved(batch: Batch(settings: DoughSettings(diameterCm: 40), startedAt: date(20, 9)), journal: [])
        defaults.set(try JSONEncoder().encode(old), forKey: "batchStore")

        let store = BatchStore(defaults: defaults)
        XCTAssertEqual(store.journal.count, 1)
        XCTAssertEqual(store.journal[0].status, .baking)
        XCTAssertEqual(store.batch?.entryID, store.journal[0].id)
        XCTAssertEqual(BatchStore(defaults: defaults).journal.count, 1, "linked once, not on every launch")
    }

    func testChecklistIgnoredWithoutBatch() {
        let store = BatchStore(defaults: defaults)
        store.toggleStep("reg-0")
        store.toggleIngredient("Water")
        store.setEatAt(date(26, 18))
        XCTAssertNil(store.batch)
    }
}

final class BarAndKeepAwakeTests: XCTestCase {
    private func timer(_ id: String, start: Date, ready: TimeInterval, latest: TimeInterval? = nil) -> RunningTimer {
        RunningTimer(stepID: id, stepText: id, start: start,
                     readyAt: start.addingTimeInterval(ready), latestAt: latest.map { start.addingTimeInterval($0) })
    }

    func testBarPrefersSoonestCountingTimerThenNextStep() {
        let now = date(20, 9)
        var batch = Batch(settings: DoughSettings(), startedAt: now)
        let steps = batch.steps
        let short = timer("a", start: now, ready: 10 * m)
        let long = timer("b", start: now, ready: 2 * d, latest: 4 * d)

        XCTAssertNil(BarContent.resolve(batch: nil, running: [], now: now))
        XCTAssertEqual(BarContent.resolve(batch: batch, running: [], now: now), .step(steps[0], of: steps.count))
        XCTAssertEqual(BarContent.resolve(batch: batch, running: [long, short], now: now), .timer(short))
        // The short one has rung: the long one is still counting.
        XCTAssertEqual(BarContent.resolve(batch: batch, running: [long, short], now: now.addingTimeInterval(11 * m)), .timer(long))
        // Only finished timers left: back to the checklist.
        XCTAssertEqual(BarContent.resolve(batch: batch, running: [short], now: now.addingTimeInterval(11 * m)),
                       .step(steps[0], of: steps.count))
        // Without a batch a finished timer still shows until it is cleared.
        XCTAssertEqual(BarContent.resolve(batch: nil, running: [short], now: now.addingTimeInterval(11 * m)), .timer(short))

        batch.completedSteps = Set(steps.map(\.id))
        XCTAssertEqual(BarContent.resolve(batch: batch, running: [], now: now), .allDone)
    }

    func testScreenStaysAwakeOnlyForShortCountingTimers() {
        let now = date(20, 9)
        let two = timer("a", start: now, ready: 2 * m)
        let ten = timer("b", start: now, ready: 10 * m)
        let rest = timer("c", start: now, ready: 1 * h, latest: 3 * h)

        XCTAssertNil(KeepAwake.until([], now: now))
        XCTAssertNil(KeepAwake.until([rest], now: now))
        XCTAssertEqual(KeepAwake.until([two, ten, rest], now: now), ten.readyAt)
        XCTAssertEqual(KeepAwake.until([two, rest], now: now.addingTimeInterval(1 * m)), two.readyAt)
        XCTAssertNil(KeepAwake.until([two, ten, rest], now: now.addingTimeInterval(10 * m)))
        XCTAssertNotNil(KeepAwake.until([timer("d", start: now, ready: 15 * m)], now: now))
    }

    func testFortySevenHoursIsEnoughForARegularBatch() {
        // Batch started Sat 26 Dec 18:00, pizza Mon 28 Dec 17:00: ~47 h. Shorter than the ideal 3 days, but fine.
        let steps = Batch(settings: DoughSettings(), startedAt: date(26, 18)).steps
        let plan = BakePlan(steps: steps, eatAt: date(28, 17), notBefore: date(26, 18))
        XCTAssertFalse(plan.tooSoon)
        XCTAssertTrue(plan.shortFerment)
        XCTAssertGreaterThan(plan.fermentation, 40 * 3600)
        XCTAssertLessThan(plan.fermentation, 2 * 86400)
        XCTAssertGreaterThanOrEqual(plan.mixAt, date(26, 18))
    }

    func testCold24HourFloor() {
        let steps = Batch(settings: DoughSettings(), startedAt: date(26, 18)).steps
        let tooShort = BakePlan(steps: steps, eatAt: date(27, 18), notBefore: date(26, 18))
        XCTAssertTrue(tooShort.tooSoon, "under a day in the fridge is not scheduled")
        let ok = BakePlan(steps: steps, eatAt: tooShort.earliestEat, notBefore: date(26, 18))
        XCTAssertFalse(ok.tooSoon)
        XCTAssertEqual(ok.fermentation, BakePlan.coldFermentFloor, accuracy: 1)
    }
}
