import Testing
@testable import Sidetrack

@Suite struct SpokenTaskNames {
    private func name(_ s: String) -> String { CheckInController.taskName(from: s) }

    @Test func leadIn() { #expect(name("now I'm going to work out") == "Work out") }
    @Test func filler() { #expect(name("Um now I'm going to wake up") == "Wake up") }
    @Test func curlyApostrophe() { #expect(name("I’m about to write the invoice") == "Write the invoice") }
    @Test func tail() { #expect(name("I need to call Dana real quick") == "Call Dana") }
    @Test func plainName() { #expect(name("project deck") == "Project deck") }
    @Test func neverEmpty() { #expect(name("um") == "Um") }
    @Test func keepsMiddle() { #expect(name("so let me review the going to market plan") == "Review the going to market plan") }
}
