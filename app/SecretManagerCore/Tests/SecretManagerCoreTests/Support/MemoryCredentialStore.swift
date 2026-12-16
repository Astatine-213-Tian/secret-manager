import Synchronization
@testable import SecretManagerCore

/// A credential store with no Keychain and no prompt behind it.
final class MemoryCredentialStore: CredentialStore {
    private struct State {
        var credentials: [ServiceAddress: DeviceCredential]
        var createFailure: CredentialStoreError?
        var unlockFailure: CredentialStoreError?
        var unlockCount = 0
    }

    private let state: Mutex<State>
    private let holdsPrompt: Bool
    private let promptShown = AsyncStream<Void>.makeStream()
    private let promptAnswered = AsyncStream<Void>.makeStream()

    /// - Parameter holdsPrompt: Makes `unlock` wait, as it does while the
    ///   unlock prompt is up, until `answerPrompt()`.
    init(
        _ credentials: [ServiceAddress: DeviceCredential] = [:],
        createFailure: CredentialStoreError? = nil,
        unlockFailure: CredentialStoreError? = nil,
        holdsPrompt: Bool = false
    ) {
        state = Mutex(State(credentials: credentials, createFailure: createFailure, unlockFailure: unlockFailure))
        self.holdsPrompt = holdsPrompt
    }

    /// Returns once `unlock` is holding its prompt.
    func waitForPrompt() async {
        for await _ in promptShown.stream { return }
    }

    func answerPrompt() {
        promptAnswered.continuation.yield()
    }

    /// How many times an unlock prompt would have appeared.
    var unlockCount: Int { state.withLock(\.unlockCount) }

    var addresses: Set<ServiceAddress> { state.withLock { Set($0.credentials.keys) } }

    func allowUnlock() {
        state.withLock { $0.unlockFailure = nil }
    }

    func hasCredential(for address: ServiceAddress) -> Bool {
        state.withLock { $0.credentials[address] != nil }
    }

    func create(for address: ServiceAddress) throws(CredentialStoreError) -> DeviceCredential {
        try state.withLock { state throws(CredentialStoreError) in
            if let failure = state.createFailure { throw failure }
            guard let credential = DeviceCredential.generate() else { throw .unavailable("no random bytes") }
            state.credentials[address] = credential
            return credential
        }
    }

    func unlock(for address: ServiceAddress) async throws(CredentialStoreError) -> DeviceCredential {
        state.withLock { $0.unlockCount += 1 }
        if holdsPrompt {
            promptShown.continuation.yield()
            for await _ in promptAnswered.stream { break }
        }
        return try state.withLock { state throws(CredentialStoreError) in
            if let failure = state.unlockFailure { throw failure }
            guard let credential = state.credentials[address] else { throw .missing }
            return credential
        }
    }

    func remove(for address: ServiceAddress) {
        state.withLock { $0.credentials[address] = nil }
    }
}
