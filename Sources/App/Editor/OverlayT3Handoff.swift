import Agents
import Document
import Foundation
import Ideas

enum OverlayT3Handoff {
    static func message(_ brief: OverlayBrief, version: UUID?, kept: [Timeline.Range], skill: Skill?) -> String {
        let take = AgentLibrary.id(brief.take)
        let versionID = version?.uuidString ?? "none (working edit)"
        let spans = kept.map { "\($0.start) to \($0.end)" }.joined(separator: ", ")
        var lines = [
            "Add editable overlays in OpenCam for take \(take).",
            "Current version ID at review: \(versionID)",
            "Kept spans at review (source seconds): \(spans.isEmpty ? "none" : spans)",
            "Before editing, verify the exact take, current version ID and kept source spans against OpenCam. If anything differs or cannot be verified, stop and ask for a fresh review.",
            "Use only the overlay instructions below. Preserve cuts, timing, color, sound and unrelated layers. Do not export, publish or change original media."
        ]
        if let skill {
            lines.append("Selected skill: \(skill.name) (\(skill.id)). Follow its overlay patterns within this brief. If you cannot find the selected skill, ask for it.")
        }
        if !brief.sent.isEmpty {
            lines.append(brief.suggestionSession == nil ? "\nReviewed manual notes (source seconds):" : "\nApproved suggestions only (source seconds):")
            for note in brief.sent {
                var details = [
                    "- \(note.start) to \(note.end): \(note.text.isEmpty ? "Follow the tag or link." : note.text)",
                    "  Note ID: \(note.id.uuidString)"
                ]
                if let tag = note.tagName {
                    details.append("  Tag: \(tag)\(note.meaning.isEmpty ? "" : ". " + note.meaning)")
                }
                if let link = note.link, let url = URL(string: link),
                   ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil {
                    details.append("  Link: \(link)")
                }
                if let placement = note.placement { details.append("  Placement: \(placement.name). \(placement.meaning)") }
                details.append("  Note location: \(note.place)")
                lines.append(contentsOf: details)
            }
            if brief.suggestionSession != nil {
                lines.append("These suggestion IDs belong to this brief. Do not look up or act on other notes.")
            }
        }
        if !brief.whole.isEmpty { lines.append("\nFor the whole video:\n\(brief.whole)") }
        if !brief.own.isEmpty { lines.append("\nLeave the reviewed transitions to OpenCam.") }
        return lines.joined(separator: "\n")
    }
}
