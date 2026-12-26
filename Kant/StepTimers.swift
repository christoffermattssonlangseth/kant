import Foundation
import Observation
import UserNotifications

/// A running timer for one method step. Stored as dates so it survives the app being closed.
struct RunningTimer: Codable, Equatable {
    let stepID: String
    let stepText: String
    let start: Date
    let readyAt: Date
    let latestAt: Date?

    func isReady(at now: Date) -> Bool { now >= readyAt }
    func isPastLatest(at now: Date) -> Bool { latestAt.map { now >= $0 } ?? false }

    func progress(at now: Date) -> Double {
        let total = readyAt.timeIntervalSince(start)
        guard total > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }
}

@Observable
final class StepTimers {
    private(set) var running: [String: RunningTimer] = [:]
    private let key = "runningTimers"
    private let center = UNUserNotificationCenter.current()

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([String: RunningTimer].self, from: data) {
            running = saved
        }
    }

    func timer(for stepID: String) -> RunningTimer? { running[stepID] }

    /// Steps whose alerts a confirmed bake plan already sends. Their timers still count down, silently.
    private(set) var quietSteps: Set<String> = []

    func isQuiet(_ stepID: String) -> Bool { quietSteps.contains(stepID) }

    func setQuiet(_ ids: Set<String>) {
        guard ids != quietSteps else { return }
        let silenced = ids.subtracting(quietSteps)
        let restored = quietSteps.subtracting(ids)
        quietSteps = ids
        removeNotifications(for: silenced)
        for id in restored { if let t = running[id] { schedule(t) } }
    }

    func start(_ step: MethodStepModel) {
        guard let t = step.timer else { return }
        let now = Date()
        let timer = RunningTimer(
            stepID: step.id,
            stepText: step.text,
            start: now,
            readyAt: now.addingTimeInterval(t.min),
            latestAt: t.max.map { now.addingTimeInterval($0) }
        )
        running[step.id] = timer
        save()
        if !quietSteps.contains(step.id) { schedule(timer) }
    }

    func cancel(_ stepID: String) {
        running[stepID] = nil
        save()
        removeNotifications(for: [stepID])
    }

    private func removeNotifications(for ids: Set<String>) {
        let all = ids.flatMap { ["\($0)-ready", "\($0)-latest"] }
        center.removePendingNotificationRequests(withIdentifiers: all)
        center.removeDeliveredNotifications(withIdentifiers: all)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(running) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func schedule(_ t: RunningTimer) {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [center] granted, _ in
            guard granted else { return }
            func add(_ id: String, _ title: String, _ body: String, at date: Date) {
                guard date.timeIntervalSinceNow > 1 else { return } // already passed (e.g. restored after a plan change)
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                content.interruptionLevel = .timeSensitive
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSinceNow, repeats: false)
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
            if let latest = t.latestAt {
                add("\(t.stepID)-ready", "Dough is ready", "\(t.stepText): the window opens now.", at: t.readyAt)
                add("\(t.stepID)-latest", "Use the dough soon", "\(t.stepText): the window closes now.", at: latest)
            } else {
                add("\(t.stepID)-ready", "Time's up", t.stepText, at: t.readyAt)
            }
        }
    }
}

extension Date {
    /// "Tue 14:30" for far-away dates, "14:30" for today.
    var doughShort: String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate(Calendar.current.isDateInToday(self) ? "HHmm" : "EEEHHmm")
        return f.string(from: self)
    }
}
