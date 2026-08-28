import Foundation

/// The words typed into the search field.
///
/// Every one of them has to turn up for a line to count, and the order they were typed
/// in does not matter — "v2 blue" finds "Blue V2" the same as "blue v2" does. Matching
/// ignores case and accents, so what is typed in a hurry still finds what was written
/// carefully.
struct SearchTerms: Equatable {
    /// Exactly what was typed, trimmed — what ranking reads, since a name that *is*
    /// the query is a better answer than one that merely contains all of its words.
    let whole: String
    let words: [String]

    init(_ query: String) {
        whole = query.trimmingCharacters(in: .whitespacesAndNewlines)
        words = whole.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    var isEmpty: Bool { words.isEmpty }

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    func matches(_ text: String) -> Bool {
        words.allSatisfy { text.range(of: $0, options: Self.options) != nil }
    }

    /// How well a name fits: the query itself first, then a name that starts with it,
    /// then one that has it somewhere, then everything that matched word by word.
    func rank(_ text: String) -> Int {
        if text.compare(whole, options: Self.options) == .orderedSame { return 0 }
        if text.range(of: whole, options: Self.options.union(.anchored)) != nil { return 1 }
        if text.range(of: whole, options: Self.options) != nil { return 2 }
        return 3
    }

    /// Where each word landed, so a row can mark them. Overlaps are possible — two
    /// words of the query can find the same stretch of text — and the marking is
    /// idempotent, so nothing has to be done about that here.
    func ranges(in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for word in words {
            var from = text.startIndex
            while let range = text.range(of: word, options: Self.options, range: from..<text.endIndex),
                  !range.isEmpty {
                found.append(range)
                from = range.upperBound
            }
        }
        return found
    }
}

/// One row of the results: a climb, a clip, or a session.
///
/// A result is a *place in a note*, not a note — which is the whole point of the
/// field. It carries enough to open exactly there: the session, the page it is
/// written on, and for a clip the attempt and the moment it starts at.
///
/// Loose prose is not one of them. The page used to answer with a fourth kind — any
/// line typed on it that was not a heading — which meant a query came back with the
/// climbs it found, the clips it found, and then a column of stray sentences that were
/// none of the things anybody searches for. Everything worth finding in this app is a
/// problem, a go, or a note about a go.
struct SearchResult: Identifiable {
    enum Kind: Int, CaseIterable, Hashable {
        case climb, clip, focus, session

        /// What the section over these rows is called.
        var title: String {
            switch self {
            case .climb: "Climbs"
            case .clip: "Clips"
            case .focus: "Focuses"
            case .session: "Sessions"
            }
        }

        /// What the empty field offers to walk through, widest first: a session holds
        /// climbs, a climb holds goes, a go holds clips — and a focus is what came out
        /// of all of it. Clips are the long one and are on the card anyway; scrolling a
        /// year of them is a real way to read back what you noticed.
        static let browsable: [Kind] = [.session, .climb, .clip, .focus]

        /// The mark beside it on the suggestions card.
        var symbol: String {
            switch self {
            case .climb: "circle.fill"
            case .clip: "bubble.left.fill"
            case .focus: "target"
            case .session: "calendar"
            }
        }
    }

    let id: String
    let kind: Kind
    let session: ClimbSession
    /// The page the match is written on. Nil for a session found by its own name,
    /// which belongs to no page.
    let tab: NoteTab?
    /// The attempt a clip was written on.
    let attemptID: UUID?
    /// Where in that attempt's video the clip starts.
    let start: TimeInterval?
    /// The name at the head of the result: the climb, or — for a go filed under no
    /// climb — the session it was taken in.
    let text: String
    /// Said at the trailing edge of that name, in the slot the note gives the attempt
    /// count: which session this is, and when.
    let context: String
    /// Drawn at the row's trailing edge — a clip's clock, a climb's attempt count,
    /// a session's date.
    let trailing: String?
    /// The climb a row is coloured by, when it has one.
    let climbName: String?
    /// The goes filed under a climb, in the order the note has them. A climb result is
    /// drawn as the climb itself — the dot, the name, and the rows under it — so the
    /// answer to "blue 3" is the problem as it stands in the note rather than a line of
    /// text saying a note mentions it. Empty for every other kind.
    var attempts: [Go] = []
    /// What a focus says. Its own line rather than `text`, which holds the name at the
    /// head of the result — a focus is written under a climb and reads as a card below
    /// that climb's name, exactly as it does on the page.
    var words: String?

    /// One go under a climb: enough to draw the real row and to open at it.
    struct Go: Identifiable {
        let id: UUID
        /// Its number within its own climb, counted the way the page counts it.
        let ordinal: Int
    }
}

/// Searching the whole journal rather than the list of sessions.
///
/// The field is used to find a problem again — "blue v2", six weeks ago — or a thing
/// noticed once and worth doing again — "hip movement", written into whichever clip it
/// happened in. Neither of those is a session, and answering both with a list of
/// sessions is answering neither, so every result here is the thing itself with the
/// session named under it.
enum SessionSearch {
    /// How many of each kind are worth showing. Past this the field has stopped being
    /// a search and become a second copy of the journal.
    private static let limit = 40

    /// Everything the query answers — or, with nothing typed and a kind named, that
    /// whole kind.
    ///
    /// Browsing is the same walk as searching with the matching step left out, rather
    /// than a second function that could drift from this one. A suggestion tapped on
    /// the empty field is "show me all of these", and all of these is what a query that
    /// matches everything would return.
    static func results(for query: String,
                        in sessions: [ClimbSession],
                        only kind: SearchResult.Kind? = nil) -> [SearchResult] {
        let terms = SearchTerms(query)
        guard !terms.isEmpty || kind != nil else { return [] }
        /// Nothing typed means everything is an answer.
        func hits(_ text: String) -> Bool { terms.isEmpty || terms.matches(text) }
        func wanted(_ this: SearchResult.Kind) -> Bool { kind == nil || kind == this }

        var climbs: [(rank: Int, result: SearchResult)] = []
        var clips: [SearchResult] = []
        var focuses: [SearchResult] = []
        var found: [SearchResult] = []

        // Sessions arrive newest first and are walked in that order, so every kind
        // comes out newest first without being sorted for it.
        for session in sessions {
            let structure = session.noteStructure
            let date = session.createdAt.formatted(.dateTime.month(.abbreviated).day())

            // Climbs. The same name twice in one note is one climb — coming back to a
            // problem later in the session is another go at it, not another problem —
            // so the attempts under both headings are counted together.
            var order: [String] = []
            var byName: [String: (name: String, tab: NoteTab, ids: [UUID])] = [:]
            for group in structure.groups {
                let key = group.name.lowercased()
                if byName[key] == nil {
                    order.append(key)
                    byName[key] = (group.name, group.tab, [])
                }
                byName[key]?.ids.append(contentsOf: group.attemptIDs)
            }
            for key in order where wanted(.climb) {
                guard let climb = byName[key], hits(climb.name) else { continue }
                // Numbered off the page rather than off this list: two headings with the
                // same name are one climb here, and each of them starts its goes at one,
                // so counting the merged run would name rows the note does not have.
                let goes = climb.ids.map {
                    SearchResult.Go(id: $0, ordinal: structure.placements[$0]?.ordinal ?? 1)
                }
                climbs.append((terms.rank(climb.name), SearchResult(
                    id: "climb-\(session.id)-\(key)",
                    kind: .climb,
                    session: session,
                    tab: climb.tab,
                    attemptID: nil,
                    start: nil,
                    text: climb.name,
                    context: "\(session.displayTitle) · \(date)",
                    trailing: nil,
                    climbName: climb.name,
                    attempts: goes)))
            }

            // Clips. One result per *go*, not per line: a clip means what it means
            // because of the go it was written on — "hip in, then reach" on the third
            // attempt of a problem you fell off twice is a different sentence from the
            // same words on the first — so the answer is the whole attempt with the
            // line that matched marked inside it. A go with three matching clips on it
            // is still one answer; three copies of the same card would be three.
            for attempt in session.orderedAttempts
            where attempt.deletedAt == nil && wanted(.clip) {
                let hit = ClipLine.lines(in: attempt.notes).first { hits($0.text) }
                guard let hit else { continue }
                let placement = structure.placements[attempt.id]
                let ordinal = placement?.ordinal ?? session.ordinal(of: attempt.id)
                let heading = placement?.climbName
                clips.append(SearchResult(
                    id: "clip-\(attempt.id)",
                    kind: .clip,
                    session: session,
                    tab: placement?.tab,
                    attemptID: attempt.id,
                    // The first line that answered is where the video opens. A go is
                    // one move long; whichever clip you meant, it is seconds away.
                    start: hit.seconds,
                    text: heading ?? session.displayTitle,
                    context: heading == nil ? date : "\(session.displayTitle) · \(date)",
                    trailing: nil,
                    climbName: heading,
                    attempts: [SearchResult.Go(id: attempt.id, ordinal: ordinal)]))
            }

            // Focuses: what you told yourself to try next, written under the climb it
            // was written about. Read off the blocks rather than off the text, because
            // a focus is a card on the page and never a line of it.
            for block in session.blockList
            where block.kind == .focus && !block.isDeleted && wanted(.focus) {
                let words = block.text.trimmingCharacters(in: .whitespaces)
                guard !words.isEmpty, hits(words) else { continue }
                let climb = block.parent?.kind == .climb
                    ? block.parent?.text.trimmingCharacters(in: .whitespaces) : nil
                focuses.append(SearchResult(
                    id: "focus-\(block.id)",
                    kind: .focus,
                    session: session,
                    tab: block.tab,
                    attemptID: nil,
                    start: nil,
                    text: (climb?.isEmpty == false ? climb : nil) ?? session.displayTitle,
                    context: climb?.isEmpty == false ? "\(session.displayTitle) · \(date)" : date,
                    trailing: nil,
                    climbName: climb?.isEmpty == false ? climb : nil,
                    words: words))
            }

            // The session itself, found by its name. Last of the four on purpose: the
            // field is for what is inside the notes far more often than for one of them.
            if wanted(.session), hits(session.displayTitle) {
                found.append(SearchResult(
                    id: "session-\(session.id)",
                    kind: .session,
                    session: session,
                    tab: nil,
                    attemptID: nil,
                    start: nil,
                    text: session.displayTitle,
                    context: session.previewText,
                    trailing: date,
                    climbName: nil))
            }
        }

        // Only the climbs are re-ordered, and only by how well the name fits: rows of
        // equal rank keep the newest-first order they were found in.
        let ranked = climbs.enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .map(\.element.result)

        return Array(ranked.prefix(limit))
            + Array(clips.prefix(limit))
            + Array(focuses.prefix(limit))
            + Array(found.prefix(limit))
    }

}

extension ClimbSession {
    /// Where one attempt sits in the note: the page it is on, the climb it is filed
    /// under, and the number it carries there.
    struct AttemptPlacement {
        let tab: NoteTab
        let climbName: String?
        let ordinal: Int
    }

    /// A climb heading and the attempts recorded under it.
    struct ClimbGroup {
        let tab: NoteTab
        let name: String
        var attemptIDs: [UUID] = []
    }

    /// The note read back as it looks on the page.
    ///
    /// The document is the truth about which attempt belongs to which climb — a climb
    /// is a heading and nothing else, and the rows under it are filed there by where
    /// they sit — so the only way to answer that outside the editor is to walk the text
    /// the way the editor does: markers count off the page's ids in order, and either
    /// kind of heading ends the group above it.
    var noteStructure: (groups: [ClimbGroup], placements: [UUID: AttemptPlacement]) {
        var groups: [ClimbGroup] = []
        var placements: [UUID: AttemptPlacement] = [:]

        for tab in NoteTab.allCases {
            let ids = attachmentIDs(for: tab)
            var index = 0
            /// The group the rows being walked are landing in, if it is a named climb.
            var current: Int?
            var ordinal = 0

            for line in documentLines(for: tab) {
                let markers = line.components(separatedBy: NoteDocument.attachmentMarker).count - 1
                let isClimb = line.hasPrefix(NoteDocument.headingMarker)
                let isSection = line.hasPrefix(NoteDocument.sectionMarker)

                if isClimb || isSection {
                    // A section heading ends a climb's group the way another climb
                    // would, so the attempts under one carry no climb name.
                    ordinal = 0
                    current = nil
                    if isClimb {
                        let name = NoteDocument.headingName(String(line.dropFirst())
                            .replacingOccurrences(of: NoteDocument.attachmentMarker, with: ""))
                        // A heading pressed and not yet typed into is a climb nobody
                        // has named; nothing is filed under it until it has one.
                        if !name.isEmpty {
                            groups.append(ClimbGroup(tab: tab, name: name))
                            current = groups.count - 1
                        }
                    }
                    index += markers
                    continue
                }

                for _ in 0..<markers {
                    defer { index += 1 }
                    guard index < ids.count else { continue }
                    let id = ids[index]
                    // A marker that is not an attempt is a climb dropped in from the
                    // library, in a note old enough to carry one. It heads what follows
                    // the way a typed heading does — its name lives on the climb rather
                    // than in the text, so the rows under it go unnamed here.
                    guard attempt(with: id) != nil else {
                        ordinal = 0
                        current = nil
                        continue
                    }
                    ordinal += 1
                    if let current { groups[current].attemptIDs.append(id) }
                    placements[id] = AttemptPlacement(tab: tab,
                                                      climbName: current.map { groups[$0].name },
                                                      ordinal: ordinal)
                }
            }
        }
        return (groups, placements)
    }
}

/// A place in the note that can be asked for by name — what a search result opens at.
///
/// A result is not a note, it is somewhere inside one, and three kinds of somewhere
/// cover all of them: the climb it names, the attempt a clip was written on, or the
/// line the words are on.
///
/// Nothing acts on it yet. It lived in `NoteEditor`, which could scroll a text view to
/// an arbitrary line; the block pages have no equivalent, so a result still opens the
/// right note on the right page and lands at the top of it. Carrying the value is what
/// makes finishing the job a matter of scrolling to a block rather than of working out
/// what to scroll to.
enum NoteReveal: Equatable {
    case climb(String)
    case attempt(UUID)
    case line(String)
}
