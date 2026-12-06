import BugeyeCore
import Foundation
import Testing

@testable import MacAdapters

@Suite struct AXPointReaderTests {
    @Test func aSecureFieldHasNoTitleAndIsTextEntry() {
        let info = AXPointReader.info(
            role: "AXTextField", subrole: "AXSecureTextField", title: "Password", description: "pw", frame: .zero)
        #expect(info.isSecure)
        #expect(info.title == nil)
        #expect(info.text == nil)
        #expect(info.isTextEntry)
    }

    @Test func titleElseDescriptionAndNeverText() {
        let button = AXPointReader.info(
            role: "AXButton", subrole: nil, title: "Save", description: "ignored",
            frame: Rect2D(x: 1, y: 2, width: 3, height: 4))
        #expect(button.title == "Save")
        #expect(button.text == nil)
        #expect(!button.isTextEntry)
        #expect(button.frame == Rect2D(x: 1, y: 2, width: 3, height: 4))
        let icon = AXPointReader.info(role: "AXButton", subrole: nil, title: "", description: "Close", frame: .zero)
        #expect(icon.title == "Close")
        let field = AXPointReader.info(role: "AXTextArea", subrole: nil, title: nil, description: nil, frame: .zero)
        #expect(field.isTextEntry)
        #expect(field.title == nil)
    }

    /// PR #17 review I1: a text field's title (or description) can be what was typed: never kept.
    @Test func textEntryElementsKeepNoTitle() {
        for (role, subrole) in [
            ("AXTextField", nil), ("AXTextArea", nil), ("AXComboBox", nil), ("AXTextField", "AXSearchField"),
        ] {
            let info = AXPointReader.info(
                role: role, subrole: subrole, title: "hunter2", description: "hunter2", frame: .zero)
            #expect(info.title == nil)
            #expect(info.text == nil)
            #expect(info.isTextEntry)
        }
    }

    @Test func untrustedAnswersNilAndWindowQueriesAreUnsupported() async throws {
        let reader = AXPointReader(isTrusted: { false })
        #expect(try await reader.element(at: Point2D(x: 10, y: 10)) == nil)
        await #expect(throws: AXPointReader.Failure.unsupported) { try await reader.elements(inWindowOf: 1) }
    }

    /// The real calls run and return (the runner isn't trusted, so they fail fast). How long they take is the
    /// runner's business: the deadline itself is tested with a fake clock below (main: 2.15 s on a cold runner
    /// failed a wall-clock bound).
    @Test func aRealQueryReturns() async throws {
        let reader = AXPointReader(deadline: 0.25, isTrusted: { true })
        _ = try await reader.element(at: Point2D(x: 5, y: 5))
    }

    /// A message that hangs until its timeout spends the deadline: the lookup stops there, sending nothing more.
    @Test func aLookupIsAbandonedOnceTheDeadlineIsSpent() {
        let rig = LookupRig(costs: ["element": 0.25])
        #expect(rig.run(deadline: 0.25) == nil)
        #expect(rig.sent == ["element"])
        #expect(rig.timeouts == [0.25])
    }

    /// Each message gets the time left, not the whole deadline.
    @Test func eachMessageGetsTheTimeLeft() {
        let rig = LookupRig(costs: ["element": 0.1, "attributes": 0.1])
        let info = rig.run(deadline: 0.25)
        #expect(info?.title == "Save")
        #expect(rig.sent == ["element", "attributes", "titles"])
        #expect(rig.timeouts.map { ($0 * 1000).rounded() } == [250, 150, 50])
    }

    /// The deadline spent after the role is read: the element is kept, without the title it had no time for.
    @Test func aRoleReadInTimeKeepsTheElementWithoutItsTitle() {
        let rig = LookupRig(costs: ["element": 0.05, "attributes": 0.1995])
        let info = rig.run(deadline: 0.25)
        #expect(info?.role == "AXButton")
        #expect(info?.title == nil)
        #expect(rig.sent == ["element", "attributes"])
    }

    /// The attributes message spends the deadline: nothing is reported, and no title is asked for.
    @Test func aDeadlineSpentReadingTheRoleAnswersNil() {
        let rig = LookupRig(costs: ["element": 0.05, "attributes": 0.5])
        #expect(rig.run(deadline: 0.25) == nil)
        #expect(rig.sent == ["element", "attributes"])
    }
}

/// Fake Accessibility messages on a fake clock: each message advances the clock by its cost, capped at the
/// timeout it was given (what `AXUIElementSetMessagingTimeout` does to a hung app), and fails when it hit it.
final class LookupRig {
    private let costs: [String: Double]
    private var clock = 100.0
    private(set) var sent: [String] = []
    private(set) var timeouts: [Float] = []

    init(costs: [String: Double]) { self.costs = costs }

    func run(deadline: Double) -> AXElementInfo? {
        AXPointReader.lookup(
            at: Point2D(x: 5, y: 5), deadline: deadline, now: { self.clock },
            messages: AXPointReader.Messages<Int>(
                elementAt: { _, timeout in self.send("element", timeout) ? 1 : nil },
                attributes: { _, timeout in
                    self.send("attributes", timeout)
                        ? ("AXButton", nil, Rect2D(x: 0, y: 0, width: 10, height: 10)) : nil
                },
                titles: { _, timeout in self.send("titles", timeout) ? ("Save", nil) : nil }))
    }

    /// True when the message answered within its timeout.
    private func send(_ name: String, _ timeout: Float) -> Bool {
        sent.append(name)
        timeouts.append(timeout)
        let cost = costs[name] ?? 0
        clock += min(cost, Double(timeout))
        return cost < Double(timeout)
    }
}
