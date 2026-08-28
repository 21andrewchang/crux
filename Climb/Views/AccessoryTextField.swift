import SwiftUI
import UIKit

/// What the bar over the keyboard does, carried down to whichever field is being typed
/// into.
///
/// Through the environment rather than threaded as arguments: every editable thing on
/// the structured page needs the same bar, and handing six closures down through a
/// heading, a draft row and a focus card is six chances for one of them to be forgotten.
struct NoteBarActions {
    var stopwatch: StopwatchModel?
    var onAddClimb: () -> Void = {}
    var onAddSection: () -> Void = {}
    var onStartAttempt: () -> Void = {}
    var onAddFocus: () -> Void = {}
}

private struct NoteBarActionsKey: EnvironmentKey {
    static let defaultValue = NoteBarActions()
}

extension EnvironmentValues {
    var noteBarActions: NoteBarActions {
        get { self[NoteBarActionsKey.self] }
        set { self[NoteBarActionsKey.self] = newValue }
    }
}

/// A single-line field that carries the app's own bar over the keyboard.
///
/// A SwiftUI `TextField` cannot: `inputAccessoryView` is a UIKit property and SwiftUI
/// exposes nothing that reaches it. The structured page was built out of `TextField`s,
/// which is why it was the one page in the app with no bar over its keyboard — and why
/// `ToolbarItemGroup(placement: .keyboard)` was the wrong fix, since that hands the bar
/// to the system to put in a toolbar of its own, container and all.
///
/// So the field is UIKit, and it hangs the very same `EditingToolbar` off itself that
/// `NoteEditor` hangs off its text view — hosted the same way, in the same
/// `AccessoryContainerView`, at the same 64pt.
/// A field that remembers it is owed the caret.
///
/// A draft row is added at the bottom of a `LazyVStack`, so when the page is scrolled
/// anywhere above it the row is not built at all — it comes into existence during the
/// scroll that reveals it, and lands in a window some frames after SwiftUI first tells
/// it that it is focused. `becomeFirstResponder` fails silently until then, so the ask
/// has to survive the wait. Waiting for the window itself is what does that; polling
/// cannot, because there is no interval that is both short enough to feel instant and
/// long enough to outlast a scroll.
final class CaretSeekingField: UITextField {
    /// What SwiftUI last said about this field. Kept on the view rather than read back
    /// out of the coordinator, so the answer is right whenever UIKit happens to ask.
    var wantsCaret = false

    /// Backspace pressed on a field that was already empty.
    var onDeleteWhenEmpty: (() -> Void)?

    /// Backspace is the natural way to take back a row you have just made: you typed
    /// nothing, you press delete, the row goes. There is nothing left in the field to
    /// delete, so the keystroke would otherwise land on nothing at all.
    ///
    /// `deleteBackward` is the hook because it is called even on an empty field —
    /// `shouldChangeCharactersIn` is not, since there is no change to make.
    override func deleteBackward() {
        let wasEmpty = (text ?? "").isEmpty
        super.deleteBackward()
        if wasEmpty { onDeleteWhenEmpty?() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard wantsCaret, window != nil, !isFirstResponder else { return }
        // A frame late: a view that has only just been given a window is not always
        // ready to be made first responder in the same turn.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.wantsCaret, self.window != nil, !self.isFirstResponder
            else { return }
            self.becomeFirstResponder()
        }
    }
}

struct AccessoryTextField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let font: UIFont
    var ink: Color = .paper
    @Binding var focus: UUID?
    let id: UUID
    /// Whether this field should hold the keyboard, as a plain value. Read off `focus`
    /// by the caller rather than out of the binding in here, so `updateUIView` has a
    /// property it can actually be diffed on.
    var isFocused: Bool
    var onCommit: () -> Void = {}
    /// Backspace on an empty field — what takes back a row you have only just made.
    var onDeleteWhenEmpty: (() -> Void)?

    @Environment(\.noteBarActions) private var actions

    func makeUIView(context: Context) -> CaretSeekingField {
        let field = CaretSeekingField()
        field.delegate = context.coordinator
        field.autocapitalizationType = .sentences
        field.returnKeyType = .done
        field.tintColor = UIColor(Color.focusYellow)
        // Never let the field itself win the size negotiation: the caller decides how
        // wide it is, either by measuring the glyphs (a heading) or by filling the card
        // (a focus).
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator,
                        action: #selector(Coordinator.editingChanged(_:)),
                        for: .editingChanged)
        field.inputAccessoryView = context.coordinator.accessory(for: actions)
        return field
    }

    func updateUIView(_ field: CaretSeekingField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        field.font = font
        field.textColor = UIColor(ink)
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.font: font, .foregroundColor: UIColor(ink).withAlphaComponent(0.4)])

        // Focus is driven from SwiftUI, so the field follows it rather than announcing
        // it — and only when it actually disagrees, or every keystroke would re-assert
        // first responder and the keyboard would flicker.
        field.onDeleteWhenEmpty = onDeleteWhenEmpty
        field.wantsCaret = isFocused
        if isFocused, !field.isFirstResponder {
            // If it is already on screen this takes straight away; if it is not, the
            // flag above is the ask, and `didMoveToWindow` honours it when the scroll
            // that reveals the row finally puts it somewhere it can be answered.
            if field.window != nil { field.becomeFirstResponder() }
        } else if !isFocused, field.isFirstResponder {
            field.resignFirstResponder()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: AccessoryTextField
        private var host: UIHostingController<EditingToolbar>?

        /// Whether this stint at the field has already been written down.
        ///
        /// Finishing announces itself twice and both are real. Return calls
        /// `textFieldShouldReturn`, which drops focus — and dropping focus is what makes
        /// the next update resign first responder, which calls `textFieldDidEndEditing`.
        /// One press, two commits, and for a draft heading that means the climb you
        /// named gets written onto the page twice.
        ///
        /// Neither can simply be deleted: the first is the only signal for Return, and
        /// the second is the only signal for tapping away. So both still fire and the
        /// commit is what happens once, cleared when the field is taken up again.
        private var committed = false

        init(parent: AccessoryTextField) { self.parent = parent }

        /// The bar itself, built once per field and kept — rebuilding it on every
        /// update would tear the accessory out from under a live keyboard.
        func accessory(for actions: NoteBarActions) -> UIView? {
            guard let stopwatch = actions.stopwatch else { return nil }
            let toolbar = EditingToolbar(
                stopwatch: stopwatch,
                onAddClimb: actions.onAddClimb,
                onAddSection: actions.onAddSection,
                onStartAttempt: actions.onStartAttempt,
                onAddFocus: actions.onAddFocus
            )
            let host = UIHostingController(rootView: toolbar)
            host.view.backgroundColor = .clear
            host.sizingOptions = [.intrinsicContentSize]
            // An accessory view straddles the keyboard's safe area, and UIKit feeds
            // that inset into the hosted SwiftUI content on and off — the bar's bottom
            // padding would randomly double. The bar spaces itself with its own
            // padding only. (Same reasoning as `NoteEditor.attachAccessoryView`.)
            host.safeAreaRegions = []
            self.host = host

            let container = AccessoryContainerView()
            container.addSubview(host.view)
            host.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                host.view.topAnchor.constraint(equalTo: container.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            return container
        }

        /// A tap makes the field first responder in UIKit before SwiftUI knows
        /// anything about it. Without this the next update read focus as still nil and
        /// resigned it again, so tapping a heading did nothing at all.
        func textFieldDidBeginEditing(_ field: UITextField) {
            committed = false
            if parent.focus != parent.id {
                parent.focus = parent.id
            }
        }

        @objc func editingChanged(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.focus = nil
            commitOnce()
            return false
        }

        func textFieldDidEndEditing(_ field: UITextField) {
            if parent.focus == parent.id { parent.focus = nil }
            commitOnce()
        }

        private func commitOnce() {
            guard !committed else { return }
            committed = true
            parent.onCommit()
        }
    }
}

/// The strip the editing bar is hosted in, above the keyboard.
///
/// A `UIInputView` rather than a plain view: UIKit gives an accessory of this class the
/// keyboard's own treatment, and the bar sits on it at a fixed 64 points. Lived in
/// `NoteEditor` until that went; this is the last piece of it still in use.
final class AccessoryContainerView: UIInputView {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 64), inputViewStyle: .default)
        backgroundColor = .clear
        autoresizingMask = .flexibleWidth
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: 64)
    }
}
