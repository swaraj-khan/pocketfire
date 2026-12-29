import Testing
import ModelHub

struct DictationDraftTests {
    @Test(arguments: [
        ("", "Hello", "Hello"),
        ("Meet at", "seven.", "Meet at seven."),
        ("Plan:\n", "Einkaufen", "Plan:\nEinkaufen"),
        ("Keep this  ", "word", "Keep this  word"),
        ("No speech", "", "No speech"),
    ])
    func appendsOnlyTheCurrentTake(original: String, take: String, expected: String) {
        #expect(DictationDraft.appending(take, to: original) == expected)
    }
}
