import AppKit
import Combine
import Document
import Editing
import SwiftUI
import Transcription

struct TranscriptPanel: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel
    @State private var search = ""
    @State private var matches: [Range<Int>] = []
    @State private var match = 0
    @AppStorage("editTab") private var panel = "transcript"
    @AppStorage("transcript.size") private var size = 16.5
    private static let allSizes = 9.0...40.0
    @FocusState private var searching: Bool
    @Environment(\.fit) private var fit
    @Environment(\.tile) private var tile
    /// Search was picked from the menu, where there is no room for its field all the time.
    @State private var finding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch edit.words {
            case .waiting: hint("Opening...")
            case .working:
                ListeningState(listening: edit.listening)
            case .ask:
                hint("Read your take as text, and cut it by deleting words. It happens on this Mac. " + (Transcriber.Ear.picked == .bark
                    ? "It needs an add-on, a free English speech model that keeps your ums: \(AddOn.transcripts.size), once. It asks before it downloads. To use Apple's instead, click the gear."
                    : "The first time, the Mac downloads Apple's English speech model."))
                Flow {
                    Button("Make transcript...") { edit.transcribe() }.howTo("Make transcript")
                    AISettingsButton.gear(.transcripts)
                }
                .focusable(false)
            case let .failed(why):
                hint(why)
                Flow {
                    Button("Try again") { edit.transcribe() }.howTo("Make transcript")
                    AISettingsButton.gear(.transcripts)
                }
                .focusable(false)
            case .ready(let words) where words.isEmpty: hint("No speech found in this take. Was the right mic picked?")
            case .ready(let words): tools(words)
            }
            // With words it is beside Clean up.
            if !hasWords, edit.words != .waiting { chat }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var hasWords: Bool { if case let .ready(words) = edit.words { !words.isEmpty } else { false } }

    private var showsChat: Bool { edit.inspector == .chat && !edit.showOverlays }

    /// As above the script in Record. It opens in the side panel, so the words stay in view.
    private var chat: some View {
        Button("Script chat") { model.toggleEditorChat() }.buttonStyle(.pill(on: showsChat)).fixedSize().focusable(false)
            .howTo(EditorChat.help, "Ask an AI about this take's script, or for a better line.").accessibilityAddTraits(showsChat ? .isSelected : [])
    }

    private var cleanUp: some View { Button("Clean up...") { panel = "cuts" }.howTo("Clean up").fixedSize() }

    private func hint(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(.quiet) }

    @ViewBuilder private func tools(_ words: [Word]) -> some View {
        if !flat || finding || !search.isEmpty { HStack(spacing: 8) {
            TextField("Search", text: $search)
                .focused($searching).howTo("Search")
                .onChange(of: search) {
                    matches = Transcript.find(search, in: words)
                    show(0)
                }
                .onSubmit { show(match + 1); searching = matches.count > 1 }
                .onExitCommand { search = ""; searching = false; finding = false }
                .onAppear { if finding { searching = true } }
                .kitField("magnifyingglass")
            if low { if !flat { more } } else if tight { more } else { sizes; more }
        } }
        if !search.isEmpty { hint(matches.isEmpty ? "Not found" : "\(match + 1) of \(matches.count). Return for the next one.") }
        if !low { Group {
            if tight {
                // On one line, so the words keep theirs. The sizes are in the menu too.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { cleanUp; chat; sizes }
                    HStack(spacing: 8) { cleanUp; chat }
                }
            } else {
                Flow {
                    cleanUp
                    chat
                    Button("Make it again") { edit.transcribe(again: true) }.howTo("Make it again")
                    AISettingsButton.gear(.transcripts)
                }
            }
        }
        .focusable(false) }
        // Always at the same place in here, so it is never made again and stays scrolled to where it was.
        TranscriptText(edit: edit, words: words, size: size).help(tight || low ? Self.how : "")
            .padding(.trailing, flat ? 34 : 0).overlay(alignment: .topTrailing) { if flat { more } }
        if !tight, !low { Text(Self.how).font(.system(size: 11)).foregroundStyle(.quiet) }
    }

    private static let how = "Click a word to go there. Select words and press Delete to cut them. Click a cut word to put it back."
    /// A small window: the words get the room.
    private var tight: Bool { fit < 0.75 }
    /// A low panel: one row of controls, the others are in the menu. Then none.
    private var low: Bool { tile.height < (tight && !tile.small ? 170 : 250) }
    private var flat: Bool { tile.height < (tight ? 150 : 200) }
    private var more: some View {
        Menu {
            if low {
                if flat { Button("Search") { finding = true } }
                Button("Clean Up...") { panel = "cuts" }
                Toggle("Chat", isOn: Binding(get: { showsChat }, set: { _ in model.toggleEditorChat() }))
            }
            if low || tight {
                Button("Larger Text") { resize(1) }
                Button("Smaller Text") { resize(-1) }
                Divider()
            }
            TranscriptMenuItems(model: model, take: edit.take)
            Divider()
            Button("Make it again") { edit.transcribe(again: true) }
            AISettingsButton(page: .transcripts) { Text("Transcript settings...") }
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(.round).menuIndicator(.hidden).fixedSize().focusable(false)
            .howTo("Make it again").accessibilityLabel("More for the transcript")
    }
    private var sizes: some View {
        TextSizeButtons(help: "Transcript text size", size: $size, range: Self.allSizes, smaller: { resize(-1) }, larger: { resize(1) })
    }

    private func resize(_ way: Double) {
        size = min(max(size + way * (size < 16 || size == 16 && way < 0 ? 1 : 2), Self.allSizes.lowerBound), Self.allSizes.upperBound)
    }

    private func show(_ n: Int) {
        guard !matches.isEmpty else { return }
        match = n % matches.count
        edit.wordPick = matches[match]
        edit.goToPick()
    }
}

private struct ListeningState: View {
    @ObservedObject var listening: EditorModel.Listening

    var body: some View {
        if case let .downloading(done) = listening.step {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: min(max(done, 0), 1)) { Text(done >= 1 ? "Checking the speech model." : "Adding Transcripts, \(Int(done * 100))% of \(AddOn.transcripts.size). This happens once.").font(.callout).foregroundStyle(.quiet) }
                Button("Cancel") { AddOnStore.shared.cancel(.transcripts) }.focusable(false).help("Stops the download. Nothing is kept.")
            }
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(listening.step == .preparing ? "Getting ready. The first time takes a minute or two." : "Listening to your take...").font(.callout).foregroundStyle(.quiet)
            }
        }
    }
}

/// In Settings.
struct TranscriptSettings: View {
    @AppStorage(Transcriber.Ear.key) private var ear = Transcriber.Ear.bark
    @ObservedObject private var addOns = AddOnStore.shared
    @Environment(\.stubbed) private var stubbed

    var body: some View {
        if stubbed != nil || Bark.works {
            Picker("Transcripts use", selection: $ear) {
                Text("Bark 3 (best)").tag(Transcriber.Ear.bark)
                Text("Apple's").tag(Transcriber.Ear.apple)
            }
            .help("What turns your voice into text.")
            Text(ear == .bark ? "Keeps your ums and repeats, so you can cut them. Free, in English, and nothing you say leaves this Mac." : "Built into macOS 26. It leaves out most ums and repeats. Nothing you say leaves this Mac.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            if ear == .bark, stubbed == nil, !addOns.isHere(.transcripts) { AddOnOffer(id: .transcripts) }
            Button("Open Add-ons") { SettingsTab.addOns.pick() }.howTo("Add-ons", "Add or remove Transcripts.")
        }
    }
}

/// The words, as text that can be selected but not typed in.
struct TranscriptText: NSViewRepresentable {
    @ObservedObject var edit: EditorModel
    let words: [Word]
    let size: Double

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        let storage = NSTextStorage(), layout = NSLayoutManager()
        let box = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(box)
        context.coordinator.storage = storage
        let text = WordsView(frame: .zero, textContainer: box)
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.isEditable = false
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 2, height: 6)
        text.textContainer?.widthTracksTextView = true
        text.delegate = context.coordinator
        text.setAccessibilityLabel("Transcript")
        text.updateDragTypeRegistration()
        scroll.documentView = text
        scroll.hasVerticalScroller = false
        scroll.drawsBackground = false
        context.coordinator.view = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) { context.coordinator.update(edit, words, size) }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var view: WordsView?
        /// The view does not keep it.
        var storage: NSTextStorage?
        private weak var edit: EditorModel?
        private var words: [Word] = []
        private var names: [String: String] = [:]
        private var places: [NSRange] = []
        /// The speakers' names in the text, which are no words: they are never picked or cut.
        private var heads: [(range: NSRange, who: String?)] = []
        private var timeline: Timeline?
        /// The layers' chips, where each is in the text, and which is selected.
        private var chips: [Int: [LayerChips.Chip]] = [:]
        private var spots: [(at: Int, chip: LayerChips.Chip)] = []
        private var chosen: String?
        private var current: Int?
        private var size = 0.0
        private var follow: AnyCancellable?
        private var updating = false

        func update(_ edit: EditorModel, _ words: [Word], _ size: Double) {
            guard let view else { return }
            updating = true
            defer { updating = false }
            if self.edit !== edit {
                self.edit = edit
                timeline = nil
                follow = edit.head.$time.sink { [weak self] _ in MainActor.assumeIsolated { self?.moved() } }
                view.onClick = { [weak self] in self?.clicked($0) }
                view.onMenu = { [weak self] in self?.menu(at: $0) }
                view.onCarry = { [weak self] in self?.carried($0, over: $1) ?? false }
                view.onDrop = { [weak self] in self?.dropped($0, on: $1) ?? false }
            }
            let wordsChanged = self.words != words
            let selected = edit.selectedLayer?.id
            let layersChanged = timeline == nil || timeline?.layers != edit.timeline.layers || chosen != selected
            let plan = wordsChanged || layersChanged ? LayerChips.plan(edit.timeline.layers ?? [], words, selected: selected) : chips
            // With a guest, who says it is written at each turn. Yours is under "".
            let host = Speaker.host()
            let people = edit.guests.isEmpty ? [:] : edit.timeline.speakers(host: host).merging(["": host]) { $1 }
            if wordsChanged || chips != plan || names != people {
                names = people
                self.words = words
                chips = plan
                spots = []
                heads = []
                let all = NSMutableString()
                places = words.enumerated().map { i, word in
                    if i > 0 { all.append(word.start - words[i - 1].end > 0.8 || word.cut != words[i - 1].cut || word.who != words[i - 1].who ? "\n\n" : " ") }
                    if !people.isEmpty, i == 0 || word.who != words[i - 1].who {
                        let name = (people[word.who ?? ""] ?? Guest.unnamed) + ":"
                        heads.append((NSRange(location: all.length, length: name.utf16.count), word.who))
                        all.append(name + "  ")
                    }
                    chip(i, all)
                    let at = all.length
                    all.append(word.text)
                    return NSRange(location: at, length: all.length - at)
                }
                if plan[words.count] != nil { all.append(" "); chip(words.count, all) }
                view.textStorage?.setAttributedString(NSAttributedString(string: all as String))
                timeline = nil
                current = nil
            }
            if timeline?.cuts != edit.timeline.cuts || layersChanged || self.size != size {
                let found = chosen != selected
                chosen = selected
                let resized = self.size != 0 && self.size != size
                timeline = edit.timeline
                self.size = size
                paint()
                if found, let spot = spots.first(where: { $0.chip.id == chosen }) { view.scrollRangeToVisible(NSRange(location: spot.at, length: 1)) }
                // Keep the place, or the text jumps.
                if resized, let current, current < places.count { view.scrollRangeToVisible(places[current]) }
            }
            let want = edit.wordPick.map(range) ?? NSRange(location: min(view.selectedRange().location, view.string.utf16.count), length: 0)
            if view.selectedRange() != want {
                view.setSelectedRange(want)
                if edit.wordPick != nil { view.scrollRangeToVisible(want) }
            }
        }

        /// Leaves room for the chips before a word. `paint` puts them there.
        private func chip(_ i: Int, _ all: NSMutableString) {
            for c in chips[i] ?? [] {
                spots.append((all.length, c))
                all.append("\u{FFFC} ")
            }
        }

        private func range(_ picked: Range<Int>) -> NSRange {
            guard !picked.isEmpty, picked.upperBound <= places.count else { return NSRange(location: 0, length: 0) }
            return NSUnionRange(places[picked.lowerBound], places[picked.upperBound - 1])
        }

        private func paint() {
            guard let storage = view?.textStorage, let timeline else { return }
            storage.beginEditing()
            let lines = NSMutableParagraphStyle()
            lines.lineHeightMultiple = 1.35
            storage.setAttributes([.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.white, .paragraphStyle: lines], range: NSRange(location: 0, length: storage.length))
            // Each name in the color that person had in the chat.
            let guests = timeline.guests ?? []
            let tints = ChatTint.give(guests.map(\.id), to: guests.reduce(into: [:]) { $0[$1.id] = $1.color })
            for head in heads {
                storage.addAttributes([.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor(ChatTint.color(head.who.flatMap { tints[$0] }))], range: head.range)
            }
            let isCut = timeline.wordCuts()
            for (word, place) in zip(words, places) where isCut(word) {
                storage.addAttributes([.foregroundColor: NSColor.white.withAlphaComponent(0.5), .strikethroughStyle: NSUnderlineStyle.single.rawValue], range: place)
            }
            for s in spots {
                let chip = NSMutableAttributedString(attributedString: LayerChips.attachment(s.chip, on: s.chip.id == chosen, size: size))
                chip.enumerateAttributes(in: NSRange(location: 0, length: chip.length)) { a, _, _ in storage.addAttributes(a, range: NSRange(location: s.at, length: 1)) }
            }
            if let l = timeline.layers?.first(where: { $0.id == chosen }), let color = l.kind?.nsColor {
                for (word, place) in zip(words, places) where !isCut(word) && word.end > l.start + 0.05 && word.start < l.end - 0.05 {
                    storage.addAttributes([.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: color], range: place)
                }
            }
            storage.endEditing()
            mark(current)
        }

        private func mark(_ index: Int?) {
            guard let view, let layout = view.layoutManager else { return }
            layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: view.string.utf16.count))
            if let target, target.upperBound <= places.count, let color = Layer.Kind.broll.nsColor.usingColorSpace(.sRGB) {
                layout.addTemporaryAttribute(.backgroundColor, value: color.withAlphaComponent(0.55), forCharacterRange: range(target))
            }
            if let index, index < places.count {
                layout.addTemporaryAttribute(.backgroundColor, value: NSColor.white.withAlphaComponent(0.28), forCharacterRange: places[index])
            }
        }

        private func moved() {
            let new = edit?.currentWord
            guard new != current, new ?? 0 < places.count else { return }
            current = new
            mark(new)
            if let new, edit?.playing == true { view?.scrollRangeToVisible(places[new]) }
        }

        // MARK: A clip from the library

        /// The sentence a dragged clip is over.
        private var target: Range<Int>?

        /// The clip that left the panel, and nothing else that happens to be text.
        private func cover(_ name: String?) -> Cover? { edit?.laying.carried.flatMap { $0.name == name ? $0 : nil } }

        private func word(at character: Int) -> Int? { places.lastIndex { $0.location <= character } ?? (places.isEmpty ? nil : 0) }

        /// `character`: nil when it left. Returns whether it can be dropped there.
        func carried(_ name: String?, over character: Int?) -> Bool {
            let new = cover(name) == nil ? nil : character.flatMap(word).flatMap { edit?.timeline.sentence(around: $0, in: words) }
            if new != target {
                target = new
                mark(current)
            }
            return new != nil
        }

        func dropped(_ name: String?, on character: Int) -> Bool {
            let found = cover(name), i = word(at: character)
            _ = carried(nil, over: nil)
            guard let edit, let found, let i else { return false }
            edit.laying.carried = nil
            edit.cover(found, word: i)
            return true
        }

        func menu(at character: Int) -> NSMenu? {
            guard let edit, let chip = spots.first(where: { $0.at == character })?.chip else { return nil }
            guard #available(macOS 14.4, *) else { return nil }
            return NSHostingMenu(rootView: LayerMenu(edit: edit, id: chip.id))
        }

        private func clicked(_ character: Int) {
            if let spot = spots.first(where: { $0.at == character }) { edit?.selectLayer(spot.chip.id); return }
            guard let edit, let i = places.firstIndex(where: { NSLocationInRange(character, $0) }) else { return }
            let word = words[i]
            if edit.timeline.isCut(word) { edit.restoreWord(i) }
            edit.aim()
            edit.go(to: word)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !updating, let view, let edit else { return }
            let r = view.selectedRange()
            let hit = r.length == 0 ? [] : places.indices.filter { NSIntersectionRange(places[$0], r).length > 0 }
            let picked = hit.first.map { $0..<hit.last! + 1 }
            if edit.wordPick != picked { edit.wordPick = picked }
        }
    }
}

/// Keys go to the editor as usual. See `AppModel.ours`.
final class WordsView: NSTextView {
    var onClick: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)  // returns when the mouse is let go
        guard selectedRange().length == 0, event.clickCount == 1, let at = character(event) else { return }
        onClick?(at)
    }

    /// The letter or chip under the mouse. nil: beside them.
    private func character(_ event: NSEvent) -> Int? {
        guard let layout = layoutManager, let box = textContainer, layout.numberOfGlyphs > 0 else { return nil }
        var p = convert(event.locationInWindow, from: nil)
        p.x -= textContainerOrigin.x
        p.y -= textContainerOrigin.y
        let glyph = layout.glyphIndex(for: p, in: box)
        return layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: box).contains(p) ? layout.characterIndexForGlyph(at: glyph) : nil
    }

    /// On a layer's chip: the same menu as on the picture.
    var onMenu: ((Int) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? { character(event).flatMap { onMenu?($0) } ?? super.menu(for: event) }

    // MARK: A clip dropped on a sentence

    var onCarry: ((String?, Int?) -> Bool)?
    var onDrop: ((String?, Int) -> Bool)?

    /// Text that can't be typed in takes no drops by itself.
    override func updateDragTypeRegistration() { registerForDraggedTypes([.string]) }

    private func character(_ drag: NSDraggingInfo) -> Int? {
        guard let layout = layoutManager, let box = textContainer else { return nil }
        let p = convert(drag.draggingLocation, from: nil)
        return layout.characterIndex(for: NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y), in: box, fractionOfDistanceBetweenInsertionPoints: nil)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { onCarry?(sender.draggingPasteboard.string(forType: .string), character(sender)) == true ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { _ = onCarry?(nil, nil) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { character(sender).map { onDrop?(sender.draggingPasteboard.string(forType: .string), $0) == true } ?? false }
    /// The words stay as they are.
    override func concludeDragOperation(_ sender: NSDraggingInfo?) {}
    override func draggingEnded(_ sender: NSDraggingInfo) { _ = onCarry?(nil, nil) }
}
