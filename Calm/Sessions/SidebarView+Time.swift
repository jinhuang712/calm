import CalmModel
import SwiftUI

/// Recent and By date, the sidebar's two views by time (specs/FEATURES.md → F2). Pinned stays
/// above them. Both keep their order still under the pointer, as Pinned does, because a session
/// that is touched moves.
extension SidebarView {
    /// Recent: one list, newest activity first, no headers.
    @ViewBuilder
    var recentSection: some View {
        let sessions = manager.workspace.recentSessions(frozen: manager.recentHold.order)
        VStack(alignment: .leading, spacing: 6.scaled) {
            if !manager.workspace.pinnedSessions.isEmpty {
                // Pinned's header is the only one on the page, so a line says where it ends.
                Rectangle().fill(style.tertiary.opacity(0.14)).frame(height: 1).padding(.horizontal, 8.scaled)
            }
            ForEach(sessions) { session in
                sessionRow(session)
            }
        }
        .animation(Motion.isReduced ? nil : .smooth(duration: 0.3), value: sessions.map(\.id))
        .modifier(HoldsRecent(manager: manager))
    }

    /// By date: the same list under Today, Yesterday, Previous 7 days and Earlier.
    @ViewBuilder
    var dateSection: some View {
        let sections = manager.workspace.daySections(frozen: manager.recentHold.order)
        VStack(alignment: .leading, spacing: Self.groupSpacing) {
            ForEach(sections) { section in
                let isFolded = manager.workspace.isFolded(section.day)
                VStack(alignment: .leading, spacing: 6.scaled) {
                    FoldHeader(
                        title: section.day.title, symbol: nil, summary: GroupSummary(section.sessions.map(\.state)),
                        isCollapsed: isFolded, style: style, toggle: { manager.toggleDay(section.day) },
                    )
                    if !isFolded {
                        ForEach(section.sessions) { session in
                            sessionRow(session)
                        }
                    }
                }
            }
        }
        .animation(Motion.isReduced ? nil : .smooth(duration: 0.3), value: sections.map { $0.sessions.map(\.id) })
        .modifier(HoldsRecent(manager: manager))
    }
}

/// Holds the list still while the pointer is over it, and until it rests (`OrderHold`).
private struct HoldsRecent: ViewModifier {
    let manager: SessionManager

    func body(content: Content) -> some View {
        content.onContinuousHover { phase in
            switch phase {
            case .active:
                manager.recentHold.pointerMoved(current: manager.workspace.recencyDates)
            case .ended:
                manager.recentHold.pointerLeft()
            }
        }
    }
}

/// The button left of the search field that switches the view (specs/UIUX.md → Layout): a square
/// with its own edge, showing the view as a 5×5 pixel glyph. It opens a menu of the three views,
/// the kind the ⌄ beside ⌘N's row opens.
struct ViewButton: View {
    let mode: SidebarMode
    let style: SidebarStyle
    let choose: (SidebarMode) -> Void
    @State private var hovering = false

    var body: some View {
        Menu {
            // Buttons with a check on the view that is showing, not a Picker: its binding would
            // take `choose` into a Sendable closure.
            ForEach(SidebarMode.allCases, id: \.self) { option in
                Button {
                    choose(option)
                } label: {
                    if option == mode {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            ModeGlyph(mode: mode, color: hovering ? style.primary : style.secondary)
                .frame(width: 38.scaled, height: 38.scaled)
                .background(RoundedRectangle(cornerRadius: 10.scaled, style: .continuous)
                    .fill(style.primary.opacity(hovering ? 0.09 : 0.055)))
                .overlay(RoundedRectangle(cornerRadius: 10.scaled, style: .continuous).strokeBorder(style.primary.opacity(0.06)))
                .contentShape(Rectangle())
        }
        .plainMenu()
        .onHover { hovering = $0 }
        .help("Sidebar view: \(mode.title)")
        .accessibilityLabel("Sidebar view")
        .accessibilityValue(mode.title)
    }
}

/// A view as a 5×5 pixel pattern, in the language of the project marks: four tiles for the groups
/// of Projects, bars that fade for Recent, a header bar over rows for By date.
struct ModeGlyph: View {
    let mode: SidebarMode
    let color: Color

    /// Rows of cells: `#` is full strength, `+` and `-` softer, `~` softest, `.` off.
    private var rows: [String] {
        switch mode {
        case .projects: ["##.##", "##.##", ".....", "##.##", "##.##"]
        case .recent: ["#####", ".....", "++++.", ".....", "~~~.."]
        case .date: ["#####", ".....", "-.-.-", ".....", "-.-.-"]
        }
    }

    /// The pattern's side in cells, and how much of the button it fills.
    private static let cells = 5.0
    private static let fill = 0.4

    private static let strengths: [Character: Double] = ["#": 1, "+": 0.7, "-": 0.55, "~": 0.4]

    var body: some View {
        Canvas { context, size in
            // Whole points per cell, so the pixels stay crisp: 3 at the standard interface size.
            let cell = (min(size.width, size.height) * Self.fill / Self.cells).rounded()
            let side = cell * Self.cells
            let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
            for (row, line) in rows.enumerated() {
                for (column, mark) in line.enumerated() {
                    guard let strength = Self.strengths[mark] else { continue }
                    let rect = CGRect(x: origin.x + CGFloat(column) * cell, y: origin.y + CGFloat(row) * cell, width: cell, height: cell)
                    context.fill(Path(rect), with: .color(color.opacity(strength)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
