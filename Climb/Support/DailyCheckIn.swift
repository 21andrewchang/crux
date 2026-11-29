import Foundation

/// The check-in is asked once a day, not once a session: the first time the app is
/// opened on a new day, before anything else. Readiness is about the morning you woke
/// up to, and a second session that evening did not wake up to a different one.
///
/// Kept in UserDefaults, outside the SwiftData store, so the store's shape is
/// untouched. Sessions still carry their own copy (`ClimbSession.checkInAnswers`):
/// the day's answers are stamped onto every session started that day, which is what
/// the list, the load engine and the cadence grid already read.
enum DailyCheckIn {
    private static let dayKey = "dailyCheckIn.day"
    private static let answersKey = "dailyCheckIn.answers"

    private static func dayString(_ date: Date = Date()) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
    }

    /// Whether today still needs answering. Only a finished check-in counts: backing
    /// out of it leaves it due, so it comes back the next time the app is opened.
    static var isDue: Bool {
        guard UserDefaults.standard.string(forKey: dayKey) == dayString() else { return true }
        let stored = UserDefaults.standard.array(forKey: answersKey) as? [Int] ?? []
        return CheckIn.readiness(stored) == nil
    }

    /// Today's answers, empty if today was skipped or not asked yet.
    static var today: [Int] {
        guard !isDue else { return [] }
        return UserDefaults.standard.array(forKey: answersKey) as? [Int] ?? []
    }

    /// Files the answers under today.
    static func record(_ answers: [Int]) {
        UserDefaults.standard.set(dayString(), forKey: dayKey)
        UserDefaults.standard.set(answers, forKey: answersKey)
    }

    /// Forgets today's check-in, so it is asked again. DEBUG `-resetCheckIn` only.
    static func reset() {
        UserDefaults.standard.removeObject(forKey: dayKey)
        UserDefaults.standard.removeObject(forKey: answersKey)
    }

    static func isToday(_ date: Date) -> Bool {
        Calendar.current.isDateInToday(date)
    }
}
