import CalmModel
import Foundation
import SwiftUI

/// The sidebar's views (specs/FEATURES.md → F2). `SidebarMode` and `Workspace` hold the rules.
extension SessionManager {
    private static let switchAnimation = Animation.easeInOut(duration: 0.2)
    /// As a group's fold (`toggleCollapsed`).
    private static let foldAnimation = Animation.easeInOut(duration: 0.18)

    /// Switches the sidebar between Projects, Recent and By date.
    func setSidebarMode(_ mode: SidebarMode) {
        guard mode != workspace.shownMode else { return }
        // A hold belongs to the list it was taken from.
        recentHold.pointerLeft()
        changeWorkspace(animation: Self.switchAnimation) { $0.setMode(mode) }
        scheduleSave()
    }

    /// Folds or opens a day of By date.
    func toggleDay(_ day: SidebarDay) {
        changeWorkspace(animation: Self.foldAnimation) { $0.setFolded(day, !$0.isFolded(day)) }
        scheduleSave()
    }

    #if DEBUG
        private static let secondsPerHour = 3600.0

        /// Self-tests: the session's last activity was `hours` ago, so By date has more than Today
        /// to show.
        func setActivityAgeForTesting(_ id: Session.ID, hours: Double) {
            let date = Date().addingTimeInterval(-hours * Self.secondsPerHour)
            changeWorkspace { workspace in
                guard let index = workspace.sessions.firstIndex(where: { $0.id == id }) else { return }
                workspace.sessions[index].touchedAt = date
                workspace.sessions[index].turnStartedAt = nil
                workspace.sessions[index].lastReport?.date = date
                // A stand-in agent's card counts from its start when it has no report.
                workspace.sessions[index].agent?.startedAt = date
            }
        }
    #endif
}
