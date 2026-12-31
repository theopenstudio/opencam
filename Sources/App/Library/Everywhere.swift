import Assist
import Document
import Editing
import Interop
import SwiftUI

/// Footage's own copies of takes. Footage moves them to the Trash itself, and only after the person clicks Delete Everywhere.
enum Everywhere {
    struct Copy: Decodable, Equatable {
        let name: String, path: String
        let size: Int64
        /// nil: on this Mac.
        let drive: String?
        let plugged: Bool
    }

    private struct Reply: Decodable {
        var copies: [Copy]?
        var receipt: String?
        var error: String?
    }

    private static func call(_ tool: URL, _ arguments: [String], limit: Double) async throws -> Reply? {
        let out = try await ClaudeCode.output(of: tool, arguments, limit: limit)
        return try? JSONDecoder().decode(Reply.self, from: out.data)
    }

    /// Empty if Footage has none, or is too old to say.
    static func copies(of movies: [URL], tool: URL?) async -> [Copy] {
        guard let tool, !movies.isEmpty else { return [] }
        return (try? await call(tool, ["copies"] + movies.map(\.path), limit: 5))??.copies ?? []
    }

    /// What to put them back with. nil: it had none after all.
    static func trash(_ movies: [URL], tool: URL) async throws -> String? {
        // It reads whole files, to be sure they're the same.
        guard let reply = try await call(tool, ["trash", "--confirmed"] + movies.map(\.path), limit: 3600) else { throw Trouble("Footage didn't answer.") }
        if let error = reply.error { throw Trouble(error) }
        return reply.receipt
    }

    static func putBack(_ receipt: String, tool: URL) async throws {
        guard let reply = try await call(tool, ["untrash", receipt], limit: 600) else { throw Trouble("Footage didn't answer.") }
        if let error = reply.error { throw Trouble(error) }
    }
}

extension AppModel {
    /// The person clicked Delete Everywhere. Footage's copies go first: if they can't, nothing does.
    func trashEverywhere(_ takes: [TakeItem]) {
        let all = allOf(takes)
        guard !all.isEmpty, !erasing, let tool = FootageHandoff.findTool() else { return }
        if let why = busy(all) { return say(why) }
        erasing = true
        say("Checking Footage's copies before deleting...")
        Task {
            defer { erasing = false }
            do {
                let receipt = try await Everywhere.trash(all.map(\.movie), tool: tool)
                if trash(takes, receipt: receipt) { sent.subtract(all.map(\.name)) } else if let receipt { try await Everywhere.putBack(receipt, tool: tool) }
                library.reload()
            } catch { problem = "Nothing was deleted. \(error.localizedDescription)" }
        }
    }
}

/// Asked when Footage has copies too.
struct EverywhereSheet: View {
    let model: AppModel
    let what: AppModel.Trashing

    /// The sidebar owns its popover and rechecks the take before accepting either choice.
    enum Choice { case cancel, local, everywhere }
    var choose: ((Choice) -> Void)?

    /// Drives to plug in.
    private var away: [String] { Set(what.copies.filter { !$0.plugged }.compactMap(\.drive)).sorted() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(what.question).font(.system(size: 15, weight: .bold)).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text("In OpenCam").font(.system(size: 12, weight: .semibold))
                    ForEach(what.takes) { line($0.title, $0.bytes, nil) }
                    Text("In Footage").font(.system(size: 12, weight: .semibold)).padding(.top, 6)
                    ForEach(what.copies, id: \.path) { line($0.name, $0.size, $0.drive ?? "this Mac") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 180).fixedSize(horizontal: false, vertical: true)
            Text("Only from OpenCam: \(sizeText(what.bytes)), and Footage keeps its \(what.copies.count == 1 ? "copy" : "copies").\nEverywhere: \(sizeText(what.bytes + what.copies.reduce(0) { $0 + $1.size })). Both go to the Trash, with edits and exports, and you can put them back.")
                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Text(away.isEmpty ? "Deleting everywhere may leave no full-quality copy. Once you empty the Trash, it's gone." : "To delete everywhere, plug in \(away.formatted(.list(type: .and))) first.")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.warn).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel", role: .cancel) { if let choose { choose(.cancel) } else { model.trashing = nil } }.keyboardShortcut(.cancelAction).help("Deletes nothing.")
                Spacer()
                Button("Delete Everywhere", role: .destructive) {
                    if let choose { return choose(.everywhere) }
                    model.trashing = nil
                    model.trashEverywhere(what.takes)
                }
                .tint(.red).disabled(!away.isEmpty).howTo("Delete everywhere")
                Button("Only from OpenCam") {
                    if let choose { return choose(.local) }
                    model.trashing = nil
                    model.trash(what.takes)
                }
                .buttonStyle(.pillMain).keyboardShortcut(choose == nil ? .defaultAction : nil).help("Moves it to the Trash here. Footage keeps its copy.")
            }
        }
        .padding(20).frame(width: 480)
    }

    private func line(_ name: String, _ size: Int64, _ place: String?) -> some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text([place, sizeText(size)].compactMap { $0 }.joined(separator: ", ")).foregroundStyle(.quiet).lineLimit(1)
        }
        .font(.system(size: 12))
    }
}
