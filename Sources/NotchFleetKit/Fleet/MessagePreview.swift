import Foundation

/// Turns an agent's Markdown message into short plain text for a card.
public enum MessagePreview {
    /// How much text is kept. The card shows a few lines of it.
    static let maxLength = 600

    /// One line per heading, paragraph line or list item, with a bullet for list items. Code
    /// blocks, tables and rules are left out, and inline marks like bold, code and links
    /// become their text. Nil when nothing is left.
    public static func plainText(_ markdown: String) -> String? {
        var lines: [String] = []
        var length = 0
        var isInCodeBlock = false
        for rawLine in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                isInCodeBlock.toggle()
                continue
            }
            if isInCodeBlock || line.isEmpty || line.hasPrefix("|") || isRule(line) { continue }

            while line.hasPrefix(">") { line = line.dropFirst().trimmingCharacters(in: .whitespaces) }
            if let heading = line.prefixMatch(of: #/#{1,6}\s+/#) { line = String(line[heading.range.upperBound...]) }
            var bullet = ""
            if let marker = line.prefixMatch(of: #/[-*+]\s+(\[[ xX]\]\s+)?/#) {
                bullet = "• "
                line = String(line[marker.range.upperBound...])
            }

            let text = inlineText(line)
            guard !text.isEmpty else { continue }
            lines.append(bullet + text)
            length += text.count + bullet.count + 1
            if length >= maxLength { break }
        }
        let text = lines.joined(separator: "\n")
        return text.isEmpty ? nil : String(text.prefix(maxLength))
    }

    /// `---`, `***` or `___`, maybe with spaces between.
    private static func isRule(_ line: String) -> Bool {
        let marks = line.filter { $0 != " " }
        guard marks.count >= 3, let first = marks.first, "-*_".contains(first) else { return false }
        return marks.allSatisfy { $0 == first }
    }

    /// Bold, italics, code and links as their text.
    private static func inlineText(_ line: String) -> String {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let parsed = try? AttributedString(markdown: line, options: options) else { return line }
        return String(parsed.characters).trimmingCharacters(in: .whitespaces)
    }
}
