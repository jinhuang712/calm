@testable import Calm
import CalmModel
import Foundation
import Testing

/// The sidebar's views as the manager keeps them (specs/FEATURES.md → F2).
@MainActor
struct SidebarViewManagerTests {
    /// Three sessions in one folder, reported 3 hours, 2 hours and 1 hour ago (`ids[0]` the oldest).
    private func fixture() throws -> (store: WorkspaceStore, ids: [Session.ID]) {
        var workspace = Workspace()
        var ids: [Session.ID] = []
        for hours in [3.0, 2.0, 1.0] {
            let session = workspace.newSession(in: "/tmp/a", gitRoot: { _ in nil })
            let index = try #require(workspace.sessions.firstIndex { $0.id == session.id })
            workspace.sessions[index].lastReport = StatusReport(
                state: .idle, message: nil, source: .hook, date: Date().addingTimeInterval(-hours * 3600),
            )
            // Opened long ago, so only the reports say what is recent.
            workspace.sessions[index].touchedAt = Date().addingTimeInterval(-100 * 3600)
            ids.append(session.id)
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "calm-views-\(UUID().uuidString).json")
        let store = WorkspaceStore(fileURL: file)
        try store.save(workspace)
        return (store, ids)
    }

    @Test func `the view the user picked is saved and comes back`() throws {
        let (store, _) = try fixture()
        let manager = SessionManager(store: store)
        #expect(manager.workspace.shownMode == .projects)

        manager.setSidebarMode(.date)
        manager.saveNow()

        #expect(SessionManager(store: store).workspace.shownMode == .date)
    }

    @Test func `the keys follow the view that is showing`() throws {
        let (store, ids) = try fixture()
        let manager = SessionManager(store: store)
        #expect(manager.orderedSessions.map(\.id) == ids)

        manager.setSidebarMode(.recent)
        #expect(manager.orderedSessions.map(\.id) == ids.reversed())
    }

    @Test func `a list held under the pointer keeps its order while a session is touched`() throws {
        let (store, ids) = try fixture()
        let manager = SessionManager(store: store)
        manager.setSidebarMode(.recent)
        manager.recentHold.pointerMoved(current: manager.workspace.recencyDates)

        manager.setActivityAgeForTesting(ids[0], hours: 0)
        #expect(manager.workspace.recentSessions().first?.id == ids[0])
        #expect(manager.orderedSessions.map(\.id) == ids.reversed())

        manager.recentHold.pointerLeft()
        #expect(manager.orderedSessions.first?.id == ids[0])
    }

    @Test func `switching view lets go of a hold taken on the other list`() throws {
        let (store, _) = try fixture()
        let manager = SessionManager(store: store)
        manager.setSidebarMode(.recent)
        manager.recentHold.pointerMoved(current: manager.workspace.recencyDates)

        manager.setSidebarMode(.date)

        #expect(manager.recentHold.order == nil)
    }
}
