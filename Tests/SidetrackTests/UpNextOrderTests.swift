import Foundation
import Testing
@testable import Sidetrack

@Suite struct UpNextOrder {
    private func task(_ name: String, left minutesAgo: Double? = nil, rank: Int? = nil) -> FocusTask {
        var t = FocusTask(name: name, status: .parked)
        t.parkedAt = minutesAgo.map { Date().addingTimeInterval(-$0 * 60) }
        t.queueRank = rank
        return t
    }

    private func names(_ tasks: [FocusTask]) -> [String] { tasks.sorted(by: FocusTask.upNextBefore).map(\.name) }

    @Test func mostRecentlyLeftFirstWithoutRanks() {
        #expect(names([task("old", left: 30), task("new", left: 1), task("queued")]) == ["new", "old", "queued"])
    }

    @Test func rankedFollowTheirRank() {
        #expect(names([task("b", left: 1, rank: 1), task("c", left: 2, rank: 2), task("a", left: 3, rank: 0)]) == ["a", "b", "c"])
    }

    @Test func justLeftGoesOnTopOfRanked() {
        #expect(names([task("a", left: 5, rank: 0), task("b", left: 6, rank: 1), task("fresh", left: 0)]) == ["fresh", "a", "b"])
    }

    @Test func rankParkedSetsTheOrderAndSkipsOthers() {
        var snap = Snapshot()
        let a = task("a"), b = task("b"), c = task("c")
        var done = task("done"); done.status = .done
        snap.tasks = [a, b, c, done]
        snap.rankParked([c.id, a.id, done.id, b.id])
        #expect(snap.tasks.map(\.queueRank) == [1, 2, 0, nil])
    }

    @Test func parkingAgainClearsTheRank() {
        var snap = Snapshot()
        let a = task("a", rank: 3)
        snap.tasks = [a]
        snap.makeCurrent(a.id, kind: .resume)
        snap.parkCurrent()
        #expect(snap.tasks[0].queueRank == nil)
    }
}
