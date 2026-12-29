import Foundation
import SwiftUI

/// The links in what somebody wrote. The words stay as they were sent, with no markdown: only an address of a web page
/// is underlined and can be clicked, and it opens in your browser.
enum ChatLinks {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func styled(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        for found in detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            guard let url = found.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  let range = Range(found.range, in: text), let at = Range(range, in: out) else { continue }
            out[at].link = url
            out[at].underlineStyle = .single
        }
        return out
    }
}
