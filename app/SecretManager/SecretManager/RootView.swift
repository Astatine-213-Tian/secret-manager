import SecretManagerCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        @Bindable var model = model
        @Bindable var window = window
        Group {
            switch model.phase {
            case .starting, .connecting:
                ProgressView()
            case .unlocking:
                ContentUnavailableView(
                    "Unlock", systemImage: "lock.open",
                    description: Text("Touch ID, or your Mac password when Touch ID is unavailable, unlocks your Secrets until the app quits.")
                )
            case .noAddress:
                ConnectView()
            case .notEnrolled:
                EnrolView()
            case .locked:
                LockedView()
            case .awaitingApproval:
                AwaitingApprovalView()
            case .unavailable(let reason):
                UnavailableView(reason: reason)
            case .unlocked:
                MainView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            if model.phase != .unlocked, let address = model.address {
                AddressBar(address: address)
            }
        }
        .task { await model.start() }
        .onChange(of: model.phase) { closeUnlessUnlocked() }
        .sheet(isPresented: $window.isEditingAddress) {
            ServiceAddressSheet()
        }
        .sheet(isPresented: $model.hasNotice) {
            NoticeSheet(notice: model.notice)
        }
    }

    private func closeUnlessUnlocked() {
        if model.phase != .unlocked { window.close() }
    }
}
