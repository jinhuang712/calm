import Foundation

/// How the sidebar arranges its sessions (specs/FEATURES.md → F2). `projects` is the groups the
/// sidebar has always had. The other two are about time: `recent` is one list, newest activity
/// first, and `date` is that list under four days.
public enum SidebarMode: String, Codable, CaseIterable, Sendable {
    case projects
    case recent
    case date

    /// What the button's menu and the palette call the view.
    public var title: String {
        switch self {
        case .projects: "Projects"
        case .recent: "Recent"
        case .date: "By date"
        }
    }

    /// Whether rows go by the clock (`Session.recencyDate`) instead of by project.
    public var isTimed: Bool {
        self != .projects
    }
}

/// The four days By date groups by. Fixed on purpose: a setting here would be a question the
/// tool asks back (PHILOSOPHY.md → What should a tool ask of its user?).
public enum SidebarDay: String, Codable, CaseIterable, Sendable {
    case today
    case yesterday
    case previousWeek
    case earlier

    /// The day `date` falls in, counted in calendar days back from `now`. A date in the future
    /// (a clock that moved) is today.
    public init(_ date: Date, now: Date = Date(), calendar: Calendar = .current) {
        let back = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch back {
        case ...0: self = .today
        case 1: self = .yesterday
        case 2 ... Self.previousWeekDays: self = .previousWeek
        default: self = .earlier
        }
    }

    /// How many days back "Previous 7 days" reaches, counting Yesterday as the first.
    private static let previousWeekDays = 7

    public var title: String {
        switch self {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .previousWeek: "Previous 7 days"
        case .earlier: "Earlier"
        }
    }

    /// Today and Yesterday are what the user is in the middle of; the older two start folded.
    public var foldsByDefault: Bool {
        self == .previousWeek || self == .earlier
    }
}

/// One day's sessions in By date, newest first.
public struct DaySection: Identifiable, Equatable, Sendable {
    public let day: SidebarDay
    public let sessions: [Session]

    public var id: SidebarDay {
        day
    }
}

public extension Session {
    /// What Recent and By date order by, so the order can be read off the cards (specs/FEATURES.md → F2):
    /// the card's own time (a working turn's start, else the last report), or the moment the
    /// session was opened or reopened, whichever is later. Not `stateSince`: a visit clears
    /// *done* and changes the state, and looking is not activity. A tool step, a rename and a
    /// `cd` change none of these either.
    var recencyDate: Date {
        [touchedAt, cornerDate].compactMap(\.self).max() ?? createdAt
    }
}

public extension Workspace {
    /// The view the sidebar is in.
    var shownMode: SidebarMode {
        sidebarMode ?? .projects
    }

    mutating func setMode(_ mode: SidebarMode) {
        sidebarMode = mode == .projects ? nil : mode
    }

    /// The clock of every session that is not pinned, as the time views see it now: what a hold
    /// keeps while the pointer is on the list.
    var recencyDates: [Session.ID: Date] {
        sessions.filter { $0.pinnedAt == nil }.reduce(into: [:]) { $0[$1.id] = $1.recencyDate }
    }

    /// The sessions Recent shows: all that are not pinned, newest activity first. `frozen` is
    /// the clock of an earlier moment (`recencyDates`); a session it doesn't know goes by the
    /// clock it has now, so a new one comes in at the top.
    func recentSessions(frozen: [Session.ID: Date]? = nil) -> [Session] {
        let date: (Session) -> Date = { frozen?[$0.id] ?? $0.recencyDate }
        return sessions.filter { $0.pinnedAt == nil }.sorted { first, second in
            if date(first) != date(second) {
                return date(first) > date(second)
            }
            return first.id.uuidString < second.id.uuidString
        }
    }

    /// The days By date shows, newest first, leaving out a day with no session.
    func daySections(frozen: [Session.ID: Date]? = nil, now: Date = Date(), calendar: Calendar = .current) -> [DaySection] {
        let date: (Session) -> Date = { frozen?[$0.id] ?? $0.recencyDate }
        let recent = recentSessions(frozen: frozen)
        return SidebarDay.allCases.compactMap { day in
            let inDay = recent.filter { SidebarDay(date($0), now: now, calendar: calendar) == day }
            return inDay.isEmpty ? nil : DaySection(day: day, sessions: inDay)
        }
    }

    /// Every session in the order it was started, the same each time. What `calm list` prints:
    /// it promises no order (specs/CLI.md → `calm list`), and none that follows the sidebar, which
    /// has three views.
    var sessionsAsStarted: [Session] {
        sessions.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }

    // MARK: Folding

    /// Whether the days view hides `day`'s sessions: the user's choice, else the day's default.
    func isFolded(_ day: SidebarDay) -> Bool {
        foldedDays?[day.rawValue] ?? day.foldsByDefault
    }

    /// Folds or opens `day`. A choice that matches the default is not kept, so the dictionary
    /// holds only what the user changed.
    mutating func setFolded(_ day: SidebarDay, _ folded: Bool) {
        var days = foldedDays ?? [:]
        if folded == day.foldsByDefault {
            days[day.rawValue] = nil
        } else {
            days[day.rawValue] = folded
        }
        foldedDays = days.isEmpty ? nil : days
    }
}
