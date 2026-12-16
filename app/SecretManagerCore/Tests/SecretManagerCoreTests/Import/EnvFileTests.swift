import Foundation
import Testing
@testable import SecretManagerCore

struct EnvFileTests {
    @Test func readsEntriesInFileOrder() throws {
        let file = try EnvFile(parsing: """
            # a comment
            API_KEY=made-up-1

              # an indented comment
            LOG_LEVEL=debug
            URL=https://example.test/?a=b
            """)
        #expect(file.entries.map(\.name) == ["API_KEY", "LOG_LEVEL", "URL"])
        #expect(file.content == "API_KEY=made-up-1\nLOG_LEVEL=debug\nURL=https://example.test/?a=b\n")
    }

    @Test func readsWindowsLineEndings() throws {
        let file = try EnvFile(parsing: "API_KEY=made-up-1\r\nPORT=8080\r\n")
        #expect(file.content == "API_KEY=made-up-1\nPORT=8080\n")
    }

    @Test func keepsSpacesAndQuotesAsPartOfTheValue() throws {
        let file = try EnvFile(parsing: "QUOTED=\"made up\"\nSINGLE='x'\nPLAIN= made up \nHALF=\"made")
        #expect(file.content == "QUOTED=\"made up\"\nSINGLE='x'\nPLAIN= made up \nHALF=\"made\n")
        #expect(file.entries.map(\.isQuoted) == [true, true, false, false])
    }

    @Test func partsTheEntriesOfOneLineAtCommas() throws {
        let file = try EnvFile(parsing: "A=1,B=2\nC=made-up-3 , D=made-up-4==,E=5\nF=6")
        #expect(file.content == "A=1\nB=2\nC=made-up-3\nD=made-up-4==\nE=5\nF=6\n")
        #expect(file.entries.map(\.follows) == [nil, "A", nil, "C", "D", nil])
    }

    @Test(arguments: [
        "HOSTS=a,b,c",
        "URL=https://example.test/?a=1,b=2",
        "A=1,lower=2",
        "A=1,B",
        "A=1, 2B=3",
        "A=1,B C=3",
        "A=1,",
    ])
    func keepsACommaThatNoNameFollows(line: String) throws {
        #expect(try EnvFile(parsing: line).content == "\(line)\n")
    }

    @Test(arguments: [
        ("made-up-1", EnvFileError.notAnEntry(line: 1)),
        ("A=1\nexport B=2", .notAnEntry(line: 2)),
        ("lower=1", .notAnEntry(line: 1)),
        ("1A=1", .notAnEntry(line: 1)),
        (" A=1", .notAnEntry(line: 1)),
        ("A B=1", .notAnEntry(line: 1)),
        ("\(String(repeating: "A", count: 129))=1", .notAnEntry(line: 1)),
        ("A=1\n\nA=2", .repeated(line: 3, name: "A")),
        ("A=1\nB=2,A=3", .repeated(line: 2, name: "A")),
        ("A=,B=2", .badValue(line: 1, name: "A", problem: "the value is empty")),
        ("A=", .badValue(line: 1, name: "A", problem: "the value is empty")),
        ("A=1\rB=2", .badValue(line: 1, name: "A", problem: "the value spans more than one line")),
        ("A=\(String(repeating: "x", count: 65537))", .badValue(line: 1, name: "A", problem: "the value is longer than 65536 bytes")),
        ("", .empty),
        ("# only a comment\n\n", .empty),
    ])
    func refusesWhatTheServiceWouldRefuse(text: String, expected: EnvFileError) {
        #expect(throws: expected) { try EnvFile(parsing: text) }
    }

    @Test func problemsNeverRepeatAValue() {
        let error = #expect(throws: EnvFileError.self) { try EnvFile(parsing: "A=made-up-1\nA=made-up-2\nmade-up-3") }
        #expect(error?.localizedDescription.contains("made-up") == false)
    }

    @Test func acceptsTheLongestNameAndValue() throws {
        let name = String(repeating: "A", count: 128)
        let file = try EnvFile(parsing: "\(name)=\(String(repeating: "x", count: 65536))")
        #expect(file.entries.map(\.name) == [name])
    }

    @Test func refusesPastedTextTheServiceWouldCallTooLarge() {
        let text = "A=1\n" + String(repeating: "#", count: EnvFile.maxBytes)
        #expect(throws: EnvFileError.tooLarge) { try EnvFile(parsing: text) }
    }

    @Test func readsAFileFromDisk() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("API_KEY=made-up-1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try EnvFile(contentsOf: url).entries.map(\.name) == ["API_KEY"])
    }

    @Test func refusesAFileThatIsTooLargeOrNotText() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let large = folder.appending(path: "large")
        try Data(repeating: UInt8(ascii: "#"), count: EnvFile.maxBytes + 1).write(to: large)
        #expect(throws: EnvFileError.tooLarge) { try EnvFile(contentsOf: large) }

        let binary = folder.appending(path: "binary")
        try Data([0x41, 0x3D, 0xFF, 0xFE]).write(to: binary)
        #expect(throws: EnvFileError.notText) { try EnvFile(contentsOf: binary) }

        let error = #expect(throws: EnvFileError.self) { try EnvFile(contentsOf: folder.appending(path: "absent")) }
        guard case .unreadable = error else {
            Issue.record("expected an unreadable file, got \(String(describing: error))")
            return
        }
    }
}
