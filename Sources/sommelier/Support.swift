import Foundation
import Darwin
import SommelierKit

enum Terminal {
    static let isInteractive = isatty(STDOUT_FILENO) == 1

    static func bold(_ text: String) -> String { color("\u{001B}[1m", text) }
    static func dim(_ text: String) -> String { color("\u{001B}[2m", text) }
    static func green(_ text: String) -> String { color("\u{001B}[32m", text) }
    static func yellow(_ text: String) -> String { color("\u{001B}[33m", text) }
    static func red(_ text: String) -> String { color("\u{001B}[31m", text) }
    static func cyan(_ text: String) -> String { color("\u{001B}[36m", text) }

    private static func color(_ code: String, _ text: String) -> String {
        isInteractive ? "\(code)\(text)\u{001B}[0m" : text
    }

    static func error(_ message: String) {
        FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
    }

    static func warn(_ message: String) {
        FileHandle.standardError.write(Data((yellow("warning: ") + message + "\n").utf8))
    }

    /// Renders a single-line download progress bar in place.
    static func progress(_ label: String, fraction: Double?) {
        guard isInteractive else { return }
        let width = 28
        if let fraction {
            let filled = Int((fraction * Double(width)).rounded())
            let bar = String(repeating: "█", count: max(0, min(width, filled)))
                + String(repeating: "░", count: max(0, width - filled))
            FileHandle.standardError.write(Data("\r  \(bar) \(Int(fraction * 100))%  \(label)".utf8))
        } else {
            FileHandle.standardError.write(Data("\r  \(label)".utf8))
        }
    }

    static func clearProgress() {
        guard isInteractive else { return }
        FileHandle.standardError.write(Data("\r\u{001B}[K".utf8))
    }
}

/// Minimal `--flag value`, `--flag=value`, `--switch`, and `--` passthrough parser.
struct Arguments {
    var positional: [String] = []
    var values: [String: String] = [:]
    var switches: Set<String> = []
    var passthrough: [String] = []

    static let valueFlags: Set<String> = [
        "exe", "name", "runtime", "recipe", "renderer", "source", "appid",
        "tail", "kind", "arch", "path", "version",
    ]

    init(_ tokens: [String]) {
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            if token == "--" {
                passthrough = Array(tokens[(index + 1)...])
                break
            }
            if token.hasPrefix("--") {
                let trimmed = String(token.dropFirst(2))
                if let equals = trimmed.firstIndex(of: "=") {
                    let key = String(trimmed[..<equals])
                    let value = String(trimmed[trimmed.index(after: equals)...])
                    values[key] = value
                } else if Self.valueFlags.contains(trimmed) {
                    if index + 1 < tokens.count, !tokens[index + 1].hasPrefix("--") {
                        values[trimmed] = tokens[index + 1]
                        index += 1
                    } else {
                        values[trimmed] = ""
                    }
                } else {
                    switches.insert(trimmed)
                }
            } else if token.hasPrefix("-"), token.count > 1 {
                let flag: String
                switch token {
                case "-h": flag = "help"
                case "-y": flag = "yes"
                case "-v": flag = "verbose"
                default: flag = String(token.dropFirst())
                }
                switches.insert(flag)
            } else {
                positional.append(token)
            }
            index += 1
        }
    }

    func value(_ name: String) -> String? {
        guard let value = values[name], !value.isEmpty else { return nil }
        return value
    }

    func has(_ name: String) -> Bool {
        switches.contains(name) || values[name] != nil
    }

    func requiredValue(_ name: String) throws -> String {
        guard let value = value(name) else {
            throw SommelierError.io("--\(name) is required. See `sommelier help`.")
        }
        return value
    }
}

func printJSON<T: Encodable>(_ value: T) {
    do {
        let data = try JSONCoding.encode(value)
        print(String(decoding: data, as: UTF8.self))
    } catch {
        Terminal.error("could not encode JSON: \(error.localizedDescription)")
    }
}
