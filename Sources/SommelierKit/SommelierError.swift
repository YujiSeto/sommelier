import Foundation

/// Errors surfaced by Sommelier's on-disk and process operations.
///
/// Every case carries enough context to be shown directly to a user: the CLI prints
/// `description` and the app shows it in an alert.
public enum SommelierError: Error, CustomStringConvertible, Equatable {
    case runtimeNotInstalled(String)
    case runtimeNotFound(String)
    case invalidRuntime(String)
    case downloadFailed(String)
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)
    case bottleNotFound(String)
    case bottleAlreadyExists(String)
    case invalidExecutable(String)
    case prefixCreationFailed(String)
    case recipeNotFound(String)
    case recipeInvalid(id: String, reason: String)
    case commandFailed(executable: String, exitCode: Int32, output: String)
    case io(String)

    public var description: String {
        switch self {
        case .runtimeNotInstalled(let id):
            return "Wine runtime '\(id)' is not installed. Run `sommelier runtimes install \(id)`."
        case .runtimeNotFound(let id):
            return "No runtime matches '\(id)'."
        case .invalidRuntime(let detail):
            return "Invalid Wine runtime: \(detail)"
        case .downloadFailed(let detail):
            return "Download failed: \(detail)"
        case .checksumMismatch(let expected, let actual):
            return "Checksum mismatch (expected \(expected.prefix(16))…, got \(actual.prefix(16))…). The download may be corrupted; try again."
        case .extractionFailed(let detail):
            return "Could not unpack the runtime: \(detail)"
        case .bottleNotFound(let id):
            return "No bottle matches '\(id)'."
        case .bottleAlreadyExists(let name):
            return "A bottle named '\(name)' already exists."
        case .invalidExecutable(let path):
            return "'\(path)' is not a runnable Windows executable (.exe)."
        case .prefixCreationFailed(let detail):
            return "Could not create the Windows prefix: \(detail)"
        case .recipeNotFound(let id):
            return "No recipe matches '\(id)'."
        case .recipeInvalid(let id, let reason):
            return "Recipe '\(id)' is invalid: \(reason)"
        case .commandFailed(let executable, let code, let output):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(executable) exited with code \(code).\(trimmed.isEmpty ? "" : "\n\(trimmed.suffix(4000))")"
        case .io(let detail):
            return detail
        }
    }
}
