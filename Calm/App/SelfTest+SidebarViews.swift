#if DEBUG
    import AppKit
    import CalmModel

    /// Self-test drivers for the sidebar's views (specs/UIUX.md → Layout). A headless run can't click
    /// the view button, so each does what the button's menu does:
    /// - `sidebar_view:<projects|recent|date>`: the sidebar goes to that view.
    /// - `age:<hours>`: the focused session's last activity was that long ago (a snapshot of
    ///   By date needs more than Today).
    /// - `fold_day:<today|yesterday|previousWeek|earlier>`: what a click on that day's header does.
    /// - `touch_session`: the focused session sends a prompt now, so it should move to the top of
    ///   Recent.
    /// - `sidebar_order`: logs the session titles in the order the sidebar shows them.
    extension MainWindowController {
        func performSidebarViewActionForTesting(_ action: String) -> Bool {
            let parts = action.split(separator: ":").map(String.init)
            let argument = parts.dropFirst().first
            switch parts.first {
            case "sidebar_view":
                guard let mode = argument.flatMap(SidebarMode.init(rawValue:)) else { return false }
                manager.setSidebarMode(mode)
            case "age":
                guard let id = focusedPane?.id, let hours = argument.flatMap(Double.init) else { return false }
                manager.setActivityAgeForTesting(id, hours: hours)
            case "fold_day":
                guard let day = argument.flatMap(SidebarDay.init(rawValue:)) else { return false }
                manager.toggleDay(day)
            case "touch_session":
                guard let id = focusedPane?.id else { return false }
                manager.setActivityAgeForTesting(id, hours: .zero)
            case "sidebar_order":
                let titles = manager.orderedSessions.map(\.displayTitle)
                FileHandle.standardError.write(Data("calm-selftest: sidebar order: \(titles.joined(separator: " | "))\n".utf8))
            default:
                return false
            }
            return true
        }
    }
#endif
