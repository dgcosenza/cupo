/// Text the user typed, prepared for display through `LocalizedStringKey`, which reads Markdown.
enum MarkdownLiteral {
    /// The characters that Markdown reads as formatting or as the start of a link, entity or tag. The colon and the at sign
    /// are included so that a web address or an e-mail address typed in a name is not turned into a link.
    private static let formatting: Set<Character> = ["\\", "`", "*", "_", "[", "]", "<", ">", "~", "&", ":", "@"]

    /// `text` with each formatting character preceded by a backslash, so that showing it as Markdown displays exactly the
    /// characters given. Text without such characters, such as "5-hour window" or "Weekly · Opus", comes back unchanged, so
    /// its localization key keeps its spelling.
    static func escape(_ text: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(text.count)
        for character in text {
            if formatting.contains(character) {
                escaped.append("\\")
            }
            escaped.append(character)
        }
        return escaped
    }
}
