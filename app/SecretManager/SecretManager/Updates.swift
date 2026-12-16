import Foundation
import Sparkle

/// Keeps a released app up to date: it looks once a day, downloads by itself
/// and installs as the app quits. A build from a checkout names no feed and
/// has none of this.
@MainActor
final class Updates {
    private let controller: SPUStandardUpdaterController

    init?() {
        guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String, !feed.isEmpty else { return nil }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func check() {
        controller.checkForUpdates(nil)
    }
}
