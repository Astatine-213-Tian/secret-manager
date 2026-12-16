import Testing
@testable import SecretManagerCore

struct SecretValueTests {
    @Test func neverDescribesItsText() {
        let value = SecretValue("made-up-value-1")
        var dumped = ""
        dump(value, to: &dumped)
        dump(["wrapped": [value]], to: &dumped)
        for text in [String(describing: value), String(reflecting: value), "\(value)", dumped] {
            #expect(text.contains("made-up") == false)
        }
    }
}
