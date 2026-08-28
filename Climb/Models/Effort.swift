import SwiftUI

/// How hard the attempt was, asked on the attempt page while the answer is still in
/// your forearms.
///
/// Four words rather than the usual RPE 1–10. A number only works when it is anchored
/// to something countable — in the weights room "RPE 8" is shorthand for two reps left
/// in the tank — and nothing has ever anchored the climbing version, so the scale gets
/// used as a mood ring. Words can carry the anchor themselves. Which anchor they should
/// carry is the open question; the words are the part worth shipping first.
enum Effort: Int, CaseIterable, Identifiable {
    case easy, medium, hard, limit

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .easy: "Easy"
        case .medium: "Med"
        case .hard: "Hard"
        case .limit: "Limit"
        }
    }

    /// The four steps of `Exertion` — see that type for why effort is violet and not
    /// red, and why it is one hue rather than four.
    var color: Color {
        switch self {
        case .easy: Exertion.easy
        case .medium: Exertion.medium
        case .hard: Exertion.hard
        case .limit: Exertion.limit
        }
    }

    /// What the search field can call it. The pill says "Med" and everybody types
    /// "medium", so the rating answers to both — a query has to find the word you would
    /// use for it, not the word there was room for on a 64pt row.
    var searchNames: String { self == .medium ? "Med Medium" : label }

    /// The same colour for the inline row, which is drawn in UIKit.
    var uiColor: UIColor { UIColor(color) }

    /// What an attempt nobody has rated is stored as. Rating is optional on purpose:
    /// logging a go has to stay one tap, and an unrated attempt is worth more than a
    /// guessed one.
    static let unrated = -1

    static func stored(_ raw: Int) -> Effort? { Effort(rawValue: raw) }
}
