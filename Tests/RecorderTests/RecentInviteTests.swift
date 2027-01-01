import XCTest
@testable import Recorder

final class RecentInviteTests: XCTestCase {
    func testFiltersByCurrentRecipientAndExcludesAlreadyTypedAddresses() {
        let entries = [
            RecentInviteEmails.Entry(email: "alex@example.com", name: "Alex Rivera", invited: Date(timeIntervalSince1970: 3)),
            RecentInviteEmails.Entry(email: "sam@example.com", name: "Sam", invited: Date(timeIntervalSince1970: 2)),
            RecentInviteEmails.Entry(email: "riley@example.com", name: "Riley", invited: Date(timeIntervalSince1970: 1)),
        ]

        XCTAssertEqual(RecentInviteEmails.matches(entries, text: "alex@example.com, ").map(\.email), ["sam@example.com", "riley@example.com"])
        XCTAssertEqual(RecentInviteEmails.matches(entries, text: "alex@example.com, al").count, 0)
        XCTAssertEqual(RecentInviteEmails.matches(entries, text: "sam@ex").map(\.email), ["sam@example.com"])
        XCTAssertEqual(RecentInviteEmails.matches(entries, text: "alex@example.com, ri").map(\.email), ["riley@example.com"])
    }

    func testChoosingReplacesTheCurrentTokenAndKeepsMultipleRecipients() {
        XCTAssertEqual(RecentInviteEmails.choosing("sam@example.com", in: "alex@example.com, sa"), "alex@example.com, sam@example.com, ")
        XCTAssertEqual(RecentInviteEmails.choosing("sam@example.com", in: "sa"), "sam@example.com, ")
    }
}
