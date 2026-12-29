import Call

/// What an invite that went to your guest page's site came to, and what to say about it.
/// A mail is never made after one went, or may have gone: that would send it twice.
enum InviteNext: Equatable {
    case sent
    /// Some went. These didn't, and can be tried again.
    case missed([String])
    /// These may have gone. Your mail app is offered, with a second click.
    case unsure([String])
    /// None went: your mail app has it ready, and this is why.
    case mailApp(String)

    init(_ outcome: InviteMail.Outcome, people: [String]) {
        switch outcome {
        case let .answered(sent, failed, unsure):
            if !unsure.isEmpty { self = .unsure(unsure + failed) }
            else if sent == 0 { self = .mailApp(Self.why(.failed)) }
            else { self = failed.isEmpty ? .sent : .missed(failed) }
        case let .notSent(problem): self = .mailApp(Self.why(problem))
        case .unclear: self = .unsure(people)
        }
    }

    static func why(_ problem: InviteMail.Problem) -> String {
        let what = switch problem {
        case .setup: "Your site isn't set up to send mail yet"
        case .unreachable: "Your site couldn't be reached"
        case .busy: "Too many mails just now"
        case .link, .expired, .refused: "Your site didn't take the invite"
        case .failed: "The mail couldn't be sent"
        }
        return what + ", so your mail app has it ready."
    }

    /// The sentence under the field. nil: nothing to say.
    var says: String? {
        switch self {
        case .sent: nil
        case let .missed(who): "Sent, but not to \(Self.named(who)). Try again."
        case .unsure: "It may have been sent. Open mail sends it yourself."
        case let .mailApp(why): why
        }
    }

    private static func named(_ who: [String]) -> String {
        who.count > 2 ? "\(who.count) of them" : who.map { SnippetPlaces.short($0, 32) }.joined(separator: " or ")
    }
}
