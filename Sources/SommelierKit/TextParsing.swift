import Foundation

/// Parses and formats the `KEY=value` text used by the advanced settings editor.
public enum EnvironmentText {
    public static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<equals]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { result[key] = value }
        }
        return result
    }

    public static func format(_ values: [String: String]) -> String {
        values.keys.sorted().map { "\($0)=\(values[$0] ?? "")" }.joined(separator: "\n")
    }
}

/// Minimal reader for Valve's text Data Format (VDF), as used by Steam.
///
/// Sommelier only needs flat `"key" "value"` pairs from `libraryfolders.vdf`
/// and app manifests, not the full nested tree.
public enum VDF {
    public static func pairs(in text: String) -> [String: String] {
        var pairs: [String: String] = [:]
        let regex = try? NSRegularExpression(pattern: "\"([^\"]+)\"\\s+\"([^\"]*)\"")
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        regex?.enumerateMatches(in: text, range: range) { match, _, _ in
            guard let match, match.numberOfRanges == 3,
                  let keyRange = Range(match.range(at: 1), in: text),
                  let valueRange = Range(match.range(at: 2), in: text) else { return }
            let key = String(text[keyRange])
            if pairs[key] == nil { pairs[key] = String(text[valueRange]) }
        }
        return pairs
    }

    public static func values(for key: String, in text: String) -> [String] {
        var values: [String] = []
        let regex = try? NSRegularExpression(pattern: "\"\(key)\"\\s+\"([^\"]*)\"")
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        regex?.enumerateMatches(in: text, range: range) { match, _, _ in
            guard let match, match.numberOfRanges == 2,
                  let valueRange = Range(match.range(at: 1), in: text) else { return }
            values.append(String(text[valueRange]))
        }
        return values
    }
}
