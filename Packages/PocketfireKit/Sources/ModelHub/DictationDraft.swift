/// The recognizer revises the whole take. Always render it against the original draft.
public enum DictationDraft {
    public static func appending(_ take: String, to original: String) -> String {
        guard !take.isEmpty else { return original }
        let separator = original.last?.isWhitespace == false ? " " : ""
        return original + separator + take
    }
}
