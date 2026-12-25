@testable import Calm
import Foundation
import Testing

struct FirstLaunchPermissionsTests {
    @Test func `an app that was never asked asks`() {
        #expect(FirstLaunchPermissions.shouldAsk(saved: nil, current: "ab12"))
    }

    @Test func `an app macOS takes for a new one asks again`() {
        #expect(FirstLaunchPermissions.shouldAsk(saved: "ab12", current: "cd34"))
    }

    @Test func `the app that was asked does not ask twice`() {
        #expect(!FirstLaunchPermissions.shouldAsk(saved: "ab12", current: "ab12"))
    }

    /// The tests run in the Debug app, signed ad hoc: macOS knows it by the hash of this one build.
    @Test func `the identity of an ad hoc build is its own hash`() {
        let identity = FirstLaunchPermissions.identity()
        #expect(identity.hasPrefix("cdhash H\""))
        #expect(identity == FirstLaunchPermissions.identity())
    }
}
