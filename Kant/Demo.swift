#if DEBUG
import UIKit

/// Debug builds only: `-demo <scene>` fills an empty store with sample bakes and a batch in the
/// fridge, for App Store screenshots. Scenes: home, method, journal, settings.
enum Demo {
    static var scene: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demo"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// The step to scroll to in the "method" scene.
    static var fridgeStepID: String? { scene == nil ? nil : liveBatchFridgeStep }
    private static var liveBatchFridgeStep: String?

    static func seed(_ store: BatchStore, timers: StepTimers) {
        guard scene != nil, store.journal.isEmpty else {
            liveBatchFridgeStep = store.batch?.steps.first(where: \.isFermentation)?.id
            return
        }
        let now = Date()
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86400) }

        let bakes: [(days: Double, settings: DoughSettings, rating: Int, tags: [String], note: String)] = [
            (33, DoughSettings(diameterCm: 30, count: 4), 3, ["Too sticky"],
             "62 % water was a lot for this flour. Try 60 next time."),
            (19, DoughSettings(diameterCm: 34, count: 6, hydrationOverride: 60), 4, ["Great rise"],
             "Three days in the fridge. So much easier to stretch."),
            (6, DoughSettings(diameterCm: 36, count: 6), 5, ["Perfect crust", "Great rise"],
             "Best one yet. Steel on the top rack, six minutes, leopard spots everywhere."),
        ]
        // `-demoPhoto`: give the bakes a photo (a plain block), for UI tests of the edit form.
        let withPhoto = ProcessInfo.processInfo.arguments.contains("-demoPhoto")
        for b in bakes {
            store.start(b.settings, now: ago(b.days + 3))
            let photo = withPhoto ? store.photos.save(UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 900)).image { ctx in
                UIColor.systemOrange.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
            }) : nil
            store.end(note: b.note, rating: b.rating, tags: b.tags, photo: photo, keep: true, now: ago(b.days))
        }

        // A batch on its second day in the fridge, pizza tomorrow at 19:00 (not on the home shot).
        guard scene == "method" || scene == "journal" else { return }
        store.start(DoughSettings(diameterCm: 36, count: 6), now: ago(1.1))
        guard let batch = store.batch else { return }
        let fridge = batch.steps.firstIndex(where: \.isFermentation) ?? 0
        for step in batch.steps.prefix(fridge) { store.toggleStep(step.id) }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        store.setEatAt(Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: tomorrow))
        liveBatchFridgeStep = batch.steps[fridge].id
    }
}
#endif
