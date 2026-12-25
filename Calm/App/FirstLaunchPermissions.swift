import AppKit
import Foundation
import Security

/// The first launch asks for everything Calm will need, one prompt after another, so none arrives
/// in the middle of work: a notification when an agent needs you, or "Calm would like to access
/// files in your Documents folder" when a shell first lists it. macOS keeps each answer for as
/// long as the app is the same one to it. A release is signed with Developer ID, so it stays the
/// same one through its updates and is asked once. A build signed ad hoc (edge, or anyone's own)
/// is a new app each time, so each asks again, once.
@MainActor
enum FirstLaunchPermissions {
    /// The app that was last asked, as `identity` names it. Replaces the old `askedForPermissions`
    /// flag, which was set once and so never asked again after an update.
    private static let askedBuild = "askedForPermissionsBuild"

    /// The folders macOS guards, which a shell started by Calm reaches as Calm. Reading one is
    /// what makes macOS ask; there is no call to ask in advance.
    private nonisolated static let guardedFolders: [FileManager.SearchPathDirectory] = [
        .documentDirectory,
        .desktopDirectory,
        .downloadsDirectory,
    ]

    /// Whether this app still has to ask. A user from before this existed has nothing saved, so the
    /// first launch after the update asks once more, which is what an update needs anyway.
    nonisolated static func shouldAsk(saved: String?, current: String) -> Bool {
        saved != current
    }

    /// What macOS tells apps apart by: the designated requirement of the code signature, the rule
    /// an update must meet to count as the same app. Signed with Developer ID it names Calm and
    /// its team, whatever the version. Signed ad hoc it is the hash of that one build. Falls back
    /// to the version when the signature cannot be read, which asks at most once per version.
    nonisolated static func identity(bundle: Bundle = .main) -> String {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var requirement: SecRequirement?
        var text: CFString?
        if SecCodeCopySelf([], &code) == errSecSuccess, let code,
           SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
           SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess, let requirement,
           SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text {
            return text as String
        }
        let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    static func askOnce() {
        // Tests and self-tests never show the user a prompt (`AttentionCenter.deliversNotifications`).
        guard AttentionCenter.deliversNotifications, !Headless.isOn else { return }
        let current = identity()
        guard shouldAsk(saved: UserDefaults.standard.string(forKey: askedBuild), current: current) else { return }
        UserDefaults.standard.set(current, forKey: askedBuild)
        Task {
            // One prompt at a time: the next waits for the answer to the one before.
            _ = await AttentionCenter.shared.requestAuthorization().value
            await Task.detached(priority: .utility) {
                for directory in guardedFolders {
                    guard let url = FileManager.default.urls(for: directory, in: .userDomainMask).first else { continue }
                    _ = try? FileManager.default.contentsOfDirectory(atPath: url.path)
                }
            }.value
        }
    }
}
