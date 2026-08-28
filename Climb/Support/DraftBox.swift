import Foundation

/// What the draft row is right now, as an object rather than as view state.
///
/// `SessionDetailView.draftKind` is the value the page draws from and it is the right
/// shape for that job. It is the wrong shape for one other job: being *asked*, later,
/// from a closure that has outlived the body pass it was made in. Such a closure carries
/// the view struct with it, and `@State` read back through one answers with the value it
/// held when the closure was made. Writes still land — the box the property wrapper
/// points at is shared — so the mismatch is silent and one-sided, which is the worst
/// kind.
///
/// The commit a `UITextField` fires as it is torn down is exactly that read. It has to
/// be able to tell "the row I belonged to has already been dealt with" from "I am the
/// row", and through a binding it could not: pressing Focus while naming a climb wrote
/// the climb, swapped the row for a focus card, and then the dying heading field asked
/// what kind the draft was, was told "climb", wrote the climb a second time and took the
/// focus card down with it.
///
/// A reference has no snapshot to go stale. Written wherever `draftKind` is written —
/// `SessionBlockView.closeDraft` is the pair of them moving together — and read by the
/// one caller that cannot trust anything else.
final class DraftBox {
    var kind: NoteBlock.Kind?

    /// The words in that row right now, for the same reason and against the same read.
    ///
    /// The kind was only half of it. A dying field hands its own text over as it goes,
    /// and that text is the *binding's* value as of the body pass the closure was made
    /// in — so a row whose words have already been written down still says them, and
    /// says them convincingly. Pressing Focus halfway through naming a climb wrote the
    /// climb, opened an empty focus card under it, and the card then committed the
    /// climb's words a second time as a focus: the clone.
    ///
    /// Kept in step by `SessionDetailView.draftWords`, which is the one binding every
    /// keystroke goes through, and emptied wherever the kind is — a draft's words are
    /// spent exactly once, and what is spent is what the box holds.
    var text = ""
}
