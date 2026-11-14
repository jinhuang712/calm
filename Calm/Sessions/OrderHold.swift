import CalmModel
import Foundation

/// How long a pointer at rest holds a list (specs/FEATURES.md → F2: Pinned's 1.5 s).
private let holdRest: Duration = .seconds(1.5)

/// Keeps a list's order still while the pointer moves over it, so a card that a change sends
/// elsewhere never slides out from under a click (specs/FEATURES.md → F2). It lasts until the
/// pointer leaves or rests: a pointer parked on the sidebar during typing holds nothing.
///
/// `Order` is what the list keeps: Pinned's session ids in order, or the clock of every session
/// that Recent and By date go by.
@MainActor
@Observable
final class OrderHold<Order: Sendable> {
    private(set) var order: Order?
    @ObservationIgnored private var release: Task<Void, Never>?
    @ObservationIgnored private let rest: Duration

    init(rest: Duration = holdRest) {
        self.rest = rest
    }

    /// The pointer moved over the list: `current` is its order on screen.
    func pointerMoved(current: @autoclosure () -> Order) {
        if order == nil {
            order = current()
        }
        release?.cancel()
        release = Task { [weak self, rest] in
            try? await Task.sleep(for: rest)
            guard !Task.isCancelled else { return }
            self?.end()
        }
    }

    func pointerLeft() {
        end()
    }

    private func end() {
        release?.cancel()
        release = nil
        guard order != nil else { return }
        Motion.animate { order = nil }
    }
}

/// Pinned's order, by session.
typealias PinnedOrderHold = OrderHold<[Session.ID]>
/// Recent's and By date's clock, by session (`Workspace.recencyDates`).
typealias RecentOrderHold = OrderHold<[Session.ID: Date]>
