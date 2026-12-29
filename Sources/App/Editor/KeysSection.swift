import AVFoundation
import Document
import Render
import SwiftUI

/// "Keys and passwords", above the masks: what was found in the screen recording, and what to do with each.
struct KeysSection: View {
    @ObservedObject var edit: EditorModel
    /// Starts with those that show unfolded. For pictures of the panel.
    var shownOpen = false
    @State private var open = false

    var body: some View {
        let rows = edit.keyRows
        let asked = rows.filter(\.key.asks), covered = rows.filter(\.key.isCovered), shown = rows.filter { !$0.key.asks && !$0.key.isCovered }
        VStack(alignment: .leading, spacing: 8) {
            Flow(spacing: 8, line: 6) {
                Text("Keys and passwords").font(.kit(.title)).accessibilityAddTraits(.isHeader)
                Button("Check again") { edit.checkKeys(again: true) }.controlSize(.small).focusable(false).disabled(edit.keysProgress != nil)
                    .howTo("Keys and passwords", "Reads the whole screen recording again. What you chose stays.")
            }
            if let part = edit.keysProgress {
                HStack(spacing: 8) {
                    ProgressView(value: part).frame(maxWidth: 110)
                    Text("\(Int((part * 100).rounded()))%").font(.system(size: 12).monospacedDigit()).foregroundStyle(.quiet)
                }
                quiet("Checking your screen for keys")
            } else if edit.keysFailed {
                Text("Your screen could not be checked for keys").font(.callout).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
            } else if rows.isEmpty {
                Text(edit.keysChecked ? "No keys or passwords found." : "Not checked yet.").font(.callout).foregroundStyle(.quiet)
            }
            quiet("Found on this Mac. An ordinary password in plain text can be missed, so look before you post.")
            ForEach(asked) { AskedKey(edit: edit, row: $0) }
            ForEach(covered) { KeyLine(edit: edit, row: $0) }
            if !shown.isEmpty {
                Button { open.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: open || shownOpen ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                        Text("\(shown.count) left showing")
                    }.font(.system(size: 12, weight: .semibold)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).foregroundStyle(.quiet)
                .howTo("Keys and passwords", "What you chose to show. Cover it again any time.")
                if open || shownOpen { ForEach(shown) { KeyLine(edit: edit, row: $0) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }

    /// When it shows, in the take.
    static func when(_ row: EditorModel.KeyRow) -> String {
        guard let first = row.times.first else { return "Not in the take now" }
        if row.times.count > 1 { return "\(row.times.count) times, first at \(clockText(first.start))" }
        return "\(clockText(first.start)) to \(clockText(first.end))"
    }
}

/// One that is not sure: the person says.
private struct AskedKey: View {
    @ObservedObject var edit: EditorModel
    let row: EditorModel.KeyRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Is this a password?").font(.system(size: 13, weight: .semibold)).foregroundStyle(Kit.amber)
            KeyPicture(row: row)
            Text(row.times.first.map { clockText($0.start) } ?? "Not in the take now").font(.system(size: 12).monospacedDigit()).foregroundStyle(.quiet)
            Flow(spacing: 6, line: 6) {
                Button("Cover") { edit.choose(.cover, key: row.id) }.howTo("Keys and passwords", "Covers it in every video of this take.")
                Button("Leave it") { edit.choose(.show, key: row.id) }.howTo("Keys and passwords", "It stays readable, and isn't asked about again.")
            }
            .controlSize(.small).focusable(false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).plate(10)
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Kit.amber, style: .init(lineWidth: edit.pickedKey == row.id ? 2 : 1, dash: [4, 3])))
        .contentShape(Rectangle())
        .onTapGesture { edit.pickKey(row.id) }
    }
}

/// One that is covered, or that shows.
private struct KeyLine: View {
    @ObservedObject var edit: EditorModel
    let row: EditorModel.KeyRow

    var body: some View {
        let picked = edit.pickedKey == row.id, covered = row.key.isCovered
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: covered ? "key.fill" : "eye").font(.system(size: 11)).foregroundStyle(covered ? ItemKind.blurs.color : .white.opacity(0.5))
                    .frame(width: 14).padding(.top, 2).accessibilityHidden(true)
                Text(row.key.name).font(.system(size: 13, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(covered ? "Show it" : "Cover it") { edit.choose(covered ? .show : .cover, key: row.id) }
                    .controlSize(.small).focusable(false).fixedSize()
                    .howTo("Keys and passwords", covered ? "Takes the cover off: it can be read in the video." : "Covers it again.")
            }
            // Under the button too, so a narrow panel doesn't break the times apart.
            Text(EditorModel.keyWords(row, covered: covered)).font(.system(size: 12).monospacedDigit()).foregroundStyle(.quiet)
                .fixedSize(horizontal: false, vertical: true).padding(.leading, 22)
            if picked, covered {
                HStack(spacing: 8) {
                    Text("Size").font(.system(size: 12)).foregroundStyle(.quiet)
                    LetGoSlider(value: ((row.key.grown ?? 1) - 0.5) / 2) { edit.sizeKey(row.id, 0.5 + $0 * 2) }
                }
                .howTo("Keys and passwords", "Makes the cover bigger or smaller.")
            }
        }
        .padding(8).plate(10)
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(picked ? ItemKind.blurs.color : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onTapGesture { edit.pickKey(row.id) }
    }
}

extension EditorModel {
    static func keyWords(_ row: KeyRow, covered: Bool) -> String {
        KeysSection.when(row) + (row.times.isEmpty ? "" : covered ? ", covered" : ", shows")
    }

    /// Every screen of it was looked at.
    var keysChecked: Bool { !screenFiles.isEmpty && screenFiles.allSatisfy { keys?.files[$0.name] != nil } }
}

/// The text in question, cut from the recording's own picture as it is shown. Never saved.
private struct KeyPicture: View {
    let row: EditorModel.KeyRow
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            if let image { Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit) }
        }
        .frame(maxWidth: .infinity).frame(height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityLabel("The text in question")
        .task(id: row.id) { image = await Self.read(row) }
    }

    static func read(_ row: EditorModel.KeyRow) async -> CGImage? {
        guard let span = row.key.spans.first else { return nil }
        let at = min(span.start + 0.05, max(span.start, span.end))
        guard let box = row.key.box(at: at) else { return nil }
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: row.url))
        maker.appliesPreferredTrackTransform = true
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (EditMedia.time(0.2), EditMedia.time(0.2))
        guard let whole = try? await maker.image(at: EditMedia.time(at)).image else { return nil }
        let w = Double(whole.width), h = Double(whole.height)
        // A little of what is around it, so it can be told what it is.
        let around = CGRect(x: box.x * w, y: box.y * h, width: box.width * w, height: box.height * h).insetBy(dx: -box.height * h * 2, dy: -box.height * h * 0.6)
        return whole.cropping(to: around.intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral)
    }
}

/// In Settings, beside the apps that are kept off the screen.
struct FindKeysSetting: View {
    static let about = "Reads the text in your screen recordings on this Mac, covers keys and codes, and asks about the rest."
    @AppStorage("findKeys") private var on = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Cover keys and passwords", isOn: $on).howTo("Keys and passwords", "Off: nothing new is looked for. Covers already made stay.")
            Text(Self.about).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 380, alignment: .leading)
        }
    }
}
