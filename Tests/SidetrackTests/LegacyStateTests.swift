import Foundation
import Testing
@testable import Sidetrack

@Suite struct LegacyState {
    /// Breaks are gone. A state file saved on one still loads, and its task is simply current.
    @Test func pausedTaskLoadsAsCurrent() throws {
        var snap = Snapshot()
        let t = FocusTask(name: "writing")
        snap.tasks = [t]
        snap.currentID = t.id
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        var json = try #require(JSONSerialization.jsonObject(with: try enc.encode(snap)) as? [String: Any])
        json["paused"] = true
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let loaded = try dec.decode(Snapshot.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(loaded.currentID == t.id)
    }
}
