import AppKit
import Testing
@testable import SecretManagerCore

/// Each test works on a pasteboard of its own, never the user's.
@MainActor
struct SystemPasteboardTests {
    let board = NSPasteboard.withUniqueName()

    @Test(.timeLimit(.minutes(1))) func givesACopiedValueForOnePaste() async throws {
        defer { board.releaseGlobally() }
        let pasteboard = SystemPasteboard(board)

        let mark = pasteboard.offerOnce("made-up-1")
        #expect(board.types?.contains(SystemPasteboard.concealedType) == true)
        // One paste may read more than once.
        #expect(board.string(forType: .string) == "made-up-1")
        #expect(board.string(forType: .string) == "made-up-1")

        while pasteboard.mark == mark { try await Task.sleep(for: .milliseconds(20)) }
        #expect(board.string(forType: .string) == nil)
        #expect(board.types?.isEmpty != false)
    }

    @Test func keepsAValueThatWasNotReadUntilItIsCleared() async throws {
        defer { board.releaseGlobally() }
        let pasteboard = SystemPasteboard(board)

        let mark = pasteboard.offerOnce("made-up-1")
        #expect(board.types?.contains(.string) == true)
        try await Task.sleep(for: .seconds(1))
        #expect(pasteboard.mark == mark)

        #expect(pasteboard.clear(ifUnchangedSince: mark))
        #expect(board.string(forType: .string) == nil)
    }

    @Test func leavesAloneWhatWasCopiedAfterwards() async throws {
        defer { board.releaseGlobally() }
        let pasteboard = SystemPasteboard(board)

        let mark = pasteboard.offerOnce("made-up-1")
        #expect(board.string(forType: .string) == "made-up-1")
        pasteboard.write("something else")
        try await Task.sleep(for: .seconds(1))
        #expect(pasteboard.clear(ifUnchangedSince: mark) == false)
        #expect(board.string(forType: .string) == "something else")
        #expect(board.types?.contains(SystemPasteboard.concealedType) == false)
    }
}
