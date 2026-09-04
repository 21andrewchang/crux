import SwiftUI
import UIKit

/// A field that wraps to as many lines as it needs and carries the app's own bar over
/// the keyboard.
///
/// `AccessoryTextField` is the same idea on one line, and everything in the note is
/// built out of it. The name at the top of a note is the one thing that cannot be: a
/// workout is called whatever it is called and the header grows to hold it, which a
/// `UITextField` will not do — it scrolls sideways instead.
///
/// So it stayed a SwiftUI `TextField(axis: .vertical)`, and a SwiftUI `TextField` has
/// nowhere to hang an `inputAccessoryView`. Which meant the one place in the app where
/// the keyboard came up with no bar over it was the first thing anybody types: you name
/// the session, and the four buttons you are about to need go under the keyboard
/// instead of riding up with it. A `UITextView` wraps and takes an accessory, so this
/// is that — the same bar, from the same `makeNoteAccessory`, as every other field.
///
/// It draws no placeholder of its own. The caller puts one behind it, because the
/// placeholder is a piece of the header's typography rather than a property of a text
/// view, and a `UITextView` has no notion of one anyway.
struct AccessoryTextView: UIViewRepresentable {
    @Binding var text: String
    let font: UIFont
    var ink: UIColor = .label
    /// Whether this field holds the keyboard. A plain `Bool` rather than SwiftUI's
    /// `@FocusState`, which reaches `.focused()` and nothing else: the responder here is
    /// UIKit's, so the flag is driven both ways by hand — set when the field takes the
    /// keyboard, honoured when someone else sets it false to give it up.
    @Binding var isFocused: Bool
    /// Return pressed, or the field left. A name is one line, so Return means done.
    var onCommit: () -> Void = {}
    /// Whether Return puts a line break in rather than putting the keyboard down.
    ///
    /// Off for a name, which is the field this was written for: a name is one line, the
    /// wrap is for a long one rather than for a second paragraph, and the key that would
    /// break it should end it instead. On for the journal, which is a page of writing —
    /// a page you cannot start a new paragraph on without the keyboard vanishing is a
    /// page you write one paragraph on.
    var takesNewlines = false
    /// How the keyboard capitalises. Words for a name — every climb and every session is
    /// named like a title — and sentences for prose, where a capital on every word is
    /// something to go back and undo.
    var capitalization: UITextAutocapitalizationType = .words

    @Environment(\.noteBarActions) private var actions

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        // Laid out at its full height rather than scrolled: the height is what SwiftUI
        // measures the header by, so the view has to be as tall as its words.
        view.isScrollEnabled = false
        // A `UITextView` comes with padding a `TextField` does not have, and the name
        // has to land on the same line as the pills under it.
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.autocapitalizationType = capitalization
        view.returnKeyType = takesNewlines ? .default : .done
        view.tintColor = .white
        view.adjustsFontForContentSizeCategory = false
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        view.font = font
        view.textColor = ink
        // Driven from SwiftUI, so the field follows rather than announces — and only
        // when the flag *changes*, never merely because it disagrees with UIKit.
        //
        // Disagreement is not an instruction. The name is the field the keyboard comes
        // up on first, and the bar over that keyboard opens rows on the page below it —
        // so the ordinary thing that happens here is the title losing first responder
        // to a draft row while its own flag has not caught up yet. Read as a
        // disagreement, that is "the title should be first responder and isn't", and
        // the very next pass through the note's body took the keyboard back off the row
        // being typed into. The row's field, ended from inside a SwiftUI update, wrote
        // its block and lost the view state the same commit sets — see
        // `SessionDetailView.askForDraft`, which is the other half of this.
        //
        // A transition is an instruction: somebody asked for the name, or asked it to
        // let go. Anything else is left alone.
        let coordinator = context.coordinator
        if isFocused != coordinator.actedOnFocus {
            coordinator.actedOnFocus = isFocused
            if isFocused {
                if !view.isFirstResponder { view.becomeFirstResponder() }
            } else if view.isFirstResponder {
                // Next turn, never this one — the same rule `AccessoryTextField` keeps,
                // and for the same reason: resigning here fires `textViewDidEndEditing`
                // from inside a SwiftUI update, and anything that hangs off a commit
                // writes into a tree that is already being rebuilt. The keyboard does
                // not notice the delay: UIKit only puts it away when a run loop turn
                // ends with nobody holding the caret.
                DispatchQueue.main.async { [weak view] in
                    guard let view, !coordinator.actedOnFocus, view.isFirstResponder
                    else { return }
                    view.resignFirstResponder()
                }
            }
        }
        // Rebuilt only when it is missing. Handing a live keyboard a new accessory tears
        // the bar out from under it mid-edit.
        if view.inputAccessoryView == nil {
            view.inputAccessoryView = context.coordinator.accessory(for: actions)
        }
    }

    /// As tall as the words at the width it is offered. Without this SwiftUI sizes a
    /// representable off `intrinsicContentSize`, which a text view answers before it
    /// knows how wide it will be — so a name that wraps was drawn on one clipped line.
    func sizeThatFits(_ proposal: ProposedViewSize,
                      uiView: UITextView,
                      context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        guard width > 0 else { return nil }
        let fitted = uiView.sizeThatFits(CGSize(width: width,
                                                height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: fitted.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AccessoryTextView
        private var host: UIHostingController<EditingToolbar>?

        /// The last value of `isFocused` this field actually did something about.
        ///
        /// Kept so the field can tell an ask apart from a flag that has simply not
        /// caught up. It is deliberately *not* cleared when the edit ends: a field the
        /// keyboard was taken from says so through the binding, and if that write is
        /// dropped — it is made from inside whatever update stole the responder — the
        /// flag stays true, and a field that had reset this would read that stale true
        /// as a fresh ask and grab the keyboard back.
        var actedOnFocus = false

        init(parent: AccessoryTextView) { self.parent = parent }

        /// The bar over the keyboard — see `makeNoteAccessory`. The host is held so it
        /// outlives the call that made it.
        func accessory(for actions: NoteBarActions) -> UIView? {
            guard let made = makeNoteAccessory(actions) else { return nil }
            host = made.1
            return made.0
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            // UIKit makes the view first responder before SwiftUI hears about the tap,
            // so the flag is caught up here rather than waiting to be told — and the
            // ask is marked as answered, since the field is already where the flag is
            // about to say it should be.
            actedOnFocus = true
            if !parent.isFocused { parent.isFocused = true }
        }

        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
        }

        func textViewDidEndEditing(_ view: UITextView) {
            if parent.isFocused { parent.isFocused = false }
            parent.onCommit()
        }

        /// Return is Done, unless the field takes newlines. A name is one line — the
        /// wrap is for a long name, not for a second paragraph — so the key that would
        /// put a break in it puts the keyboard down instead. See `takesNewlines`.
        func textView(_ view: UITextView,
                      shouldChangeTextIn range: NSRange,
                      replacementText text: String) -> Bool {
            guard text == "\n", !parent.takesNewlines else { return true }
            view.resignFirstResponder()
            return false
        }
    }
}
