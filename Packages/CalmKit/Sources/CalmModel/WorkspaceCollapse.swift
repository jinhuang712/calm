public extension Workspace {
    mutating func setCollapsed(_ projectID: Project.ID, _ collapsed: Bool) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        projects[index].isCollapsed = collapsed
    }

    /// Whether the sidebar hides `sessionID` because its group is collapsed.
    func isInCollapsedGroup(_ sessionID: Session.ID) -> Bool {
        guard let session = session(sessionID) else { return false }
        if session.pinnedAt != nil {
            return pinnedIsCollapsed == true
        }
        switch shownMode {
        case .projects: return project(session.projectID)?.isCollapsed ?? false
        case .recent: return false
        case .date: return isFolded(SidebarDay(session.recencyDate))
        }
    }

    /// Opens the group holding `sessionID` if it is collapsed. A session put on screen is never
    /// out of sight in the sidebar, whichever way it got there (specs/FEATURES.md → F2).
    mutating func reveal(_ sessionID: Session.ID) {
        guard let session = session(sessionID) else { return }
        if session.pinnedAt != nil {
            pinnedIsCollapsed = nil
        } else {
            // Both places, whatever the view: the one the user switches to has it open.
            setCollapsed(session.projectID, false)
            setFolded(SidebarDay(session.recencyDate), false)
        }
    }
}
