@testable import CalmModel
import Foundation
import Testing

/// Recent and By date (specs/FEATURES.md → F2).
@Suite("Sidebar views")
struct SidebarModeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    /// Noon on 2026-11-14, a Saturday.
    private var now: Date {
        Date(timeIntervalSince1970: 1_794_657_600)
    }

    private func ago(_ hours: Double) -> Date {
        now.addingTimeInterval(-hours * 3600)
    }

    /// A session whose last report was `hours` ago.
    private func session(in project: Project, reportedHoursAgo hours: Double, state: SessionState = .idle) -> Session {
        var session = Session(projectID: project.id, workingDirectory: project.path, createdAt: ago(1000))
        session.touchedAt = nil
        session.lastReport = StatusReport(state: state, message: nil, source: .hook, date: ago(hours))
        return session
    }

    private func fixture() -> (Workspace, [Session]) {
        var workspace = Workspace()
        let calm = workspace.addProject(path: "/code/calm")
        let blog = workspace.addProject(path: "/code/blog")
        // Newest to oldest: 1 minute, 26 minutes, 3 hours, 26 hours, 3 days, 12 days ago.
        let all = [
            session(in: calm, reportedHoursAgo: 1.0 / 60),
            session(in: blog, reportedHoursAgo: 26.0 / 60),
            session(in: calm, reportedHoursAgo: 3),
            session(in: blog, reportedHoursAgo: 26),
            session(in: calm, reportedHoursAgo: 72),
            session(in: blog, reportedHoursAgo: 288),
        ]
        workspace.sessions = all
        return (workspace, all)
    }

    @Test
    func `the days count calendar days back from now`() {
        #expect(SidebarDay(ago(0.5), now: now, calendar: calendar) == .today)
        #expect(SidebarDay(ago(11), now: now, calendar: calendar) == .today) // 01:00 the same day
        #expect(SidebarDay(ago(13), now: now, calendar: calendar) == .yesterday) // 23:00 the day before
        #expect(SidebarDay(ago(24 * 2), now: now, calendar: calendar) == .previousWeek)
        #expect(SidebarDay(ago(24 * 7), now: now, calendar: calendar) == .previousWeek)
        #expect(SidebarDay(ago(24 * 8), now: now, calendar: calendar) == .earlier)
        #expect(SidebarDay(now.addingTimeInterval(3600), now: now, calendar: calendar) == .today)
    }

    @Test
    func `only the older two days start folded`() {
        #expect(SidebarDay.allCases.filter(\.foldsByDefault) == [.previousWeek, .earlier])
    }

    @Test
    func `recent lists the newest activity first`() {
        let (workspace, all) = fixture()
        #expect(workspace.recentSessions().map(\.id) == all.map(\.id))
    }

    @Test
    func `by date groups the same list under its days and leaves an empty day out`() {
        let (workspace, all) = fixture()
        let sections = workspace.daySections(now: now, calendar: calendar)
        #expect(sections.map(\.day) == [.today, .yesterday, .previousWeek, .earlier])
        #expect(sections.map { $0.sessions.map(\.id) } == [
            [all[0].id, all[1].id, all[2].id], [all[3].id], [all[4].id], [all[5].id],
        ])

        var fewer = workspace
        fewer.sessions.removeAll { $0.id == all[3].id }
        #expect(fewer.daySections(now: now, calendar: calendar).map(\.day) == [.today, .previousWeek, .earlier])
    }

    @Test
    func `a pinned session is in neither time list`() {
        var (workspace, all) = fixture()
        workspace.setPin(all[0].id, true)
        #expect(!workspace.recentSessions().contains { $0.id == all[0].id })
        #expect(workspace.daySections(now: now, calendar: calendar).flatMap(\.sessions).count == 5)
    }

    @Test
    func `a state change alone does not move a row`() {
        var (workspace, all) = fixture()
        // The oldest session turns done, as a visit would clear it: its report keeps its date.
        let before = workspace.recentSessions().map(\.id)
        workspace.sessions[5].state = .done
        workspace.sessions[5].stateSince = now
        #expect(workspace.recentSessions().map(\.id) == before)
        #expect(before.last == all[5].id)
    }

    @Test
    func `a report moves the row to the top`() {
        var (workspace, all) = fixture()
        workspace.sessions[3].lastReport = StatusReport(state: .done, message: nil, source: .hook, date: now)
        #expect(workspace.recentSessions().first?.id == all[3].id)
    }

    @Test
    func `a working session counts from its turn's start`() {
        var (workspace, all) = fixture()
        // A turn begun 4 hours ago, reported working since: it sits where its card's time says.
        workspace.sessions[5].state = .working
        workspace.sessions[5].turnStartedAt = ago(4)
        workspace.sessions[5].lastReport = StatusReport(state: .working, message: nil, source: .hook, date: ago(0.1))
        let order = workspace.recentSessions().map(\.id)
        #expect(order.firstIndex(of: all[5].id) == 3)
    }

    @Test
    func `a reopened session is new activity and keeps its place in its group`() throws {
        var (workspace, all) = fixture()
        let calm = workspace.projects[0]
        let closed = ClosedSession(all[4], in: workspace)
        workspace.sessions.removeAll { $0.id == all[4].id }
        let reopened = try workspace.reopen(#require(closed), in: calm.path)
        #expect(workspace.recentSessions().first?.id == reopened.id)
        #expect(reopened.createdAt == all[4].createdAt)
    }

    @Test
    func `a held clock keeps rows and days still while a session is touched`() {
        var (workspace, all) = fixture()
        let held = workspace.recencyDates
        workspace.sessions[5].lastReport = StatusReport(state: .done, message: nil, source: .hook, date: now)

        #expect(workspace.recentSessions(frozen: held).map(\.id) == all.map(\.id))
        #expect(workspace.recentSessions().first?.id == all[5].id)
        let sections = workspace.daySections(frozen: held, now: now, calendar: calendar)
        #expect(sections.last?.sessions.map(\.id) == [all[5].id])
    }

    @Test
    func `a session new to a held clock comes in at the top`() {
        var (workspace, all) = fixture()
        let held = workspace.recencyDates
        let calm = workspace.projects[0]
        let new = Session(projectID: calm.id, workingDirectory: calm.path)
        workspace.sessions.append(new)
        let order = workspace.recentSessions(frozen: held).map(\.id)
        #expect(order.first == new.id)
        #expect(Array(order.dropFirst()) == all.map(\.id))
    }

    @Test
    func `keys count the place on screen in the view that is showing`() {
        var (workspace, all) = fixture()
        workspace.setPin(all[4].id, true)
        // Projects: pinned first, then each project's sessions as started.
        let byProject = workspace.sidebarSessions().map(\.id)
        #expect(byProject.first == all[4].id)
        workspace.setMode(.recent)
        #expect(workspace.sidebarSessions().map(\.id) == [all[4].id, all[0].id, all[1].id, all[2].id, all[3].id, all[5].id])
        workspace.setMode(.date)
        #expect(workspace.sidebarSessions().map(\.id) == [all[4].id, all[0].id, all[1].id, all[2].id, all[3].id, all[5].id])
    }

    @Test
    func `the list a script reads is the same in every view`() {
        var (workspace, all) = fixture()
        let started = workspace.sessionsAsStarted.map(\.id)
        #expect(Set(started) == Set(all.map(\.id)))
        workspace.setMode(.recent)
        #expect(workspace.sessionsAsStarted.map(\.id) == started)
        workspace.setMode(.date)
        #expect(workspace.sessionsAsStarted.map(\.id) == started)
    }

    @Test
    func `the day the user opens or folds against its default is kept, the default is not`() {
        var workspace = Workspace()
        #expect(workspace.isFolded(.earlier))
        #expect(!workspace.isFolded(.today))

        workspace.setFolded(.earlier, false)
        workspace.setFolded(.today, true)
        #expect(!workspace.isFolded(.earlier))
        #expect(workspace.isFolded(.today))
        #expect(workspace.foldedDays?.count == 2)

        workspace.setFolded(.earlier, true)
        workspace.setFolded(.today, false)
        #expect(workspace.foldedDays == nil)
    }

    @Test
    func `putting a session on screen opens the day it is in`() {
        var (workspace, all) = fixture()
        workspace.setMode(.date)
        let oldest = all[5]
        #expect(workspace.isInCollapsedGroup(oldest.id))
        workspace.reveal(oldest.id)
        #expect(!workspace.isInCollapsedGroup(oldest.id))
    }

    @Test
    func `fold all and unfold all reach the days too`() {
        var workspace = Workspace()
        workspace.setAllCollapsed(true)
        #expect(SidebarDay.allCases.allSatisfy { workspace.isFolded($0) })
        workspace.setAllCollapsed(false)
        #expect(SidebarDay.allCases.allSatisfy { !workspace.isFolded($0) })
    }

    @Test
    func `a state file from before the views reads as Projects, and the view survives a save`() throws {
        var workspace = Workspace()
        #expect(workspace.shownMode == .projects)
        let old = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(workspace))
        #expect(old.shownMode == .projects)
        #expect(old.sidebarMode == nil)

        workspace.setMode(.date)
        workspace.setFolded(.earlier, false)
        let saved = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(workspace))
        #expect(saved.shownMode == .date)
        #expect(!saved.isFolded(.earlier))

        workspace.setMode(.projects)
        #expect(workspace.sidebarMode == nil)
    }
}
