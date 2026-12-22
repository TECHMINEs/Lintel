import Foundation

/// What was typed. An option nobody knows is an error, since a misspelt one would otherwise be ignored in silence.
struct Arguments {
    let command: String
    let files: [String]
    let raw: [String]
    private let options: [String: String]
    private let flags: Set<String>

    /// Options that take a value, and those that don't.
    static let valued: Set<String> = ["--page", "--out", "--as", "--calibrate", "--limit", "--part", "--cutoff", "--ppm", "--span", "--width", "--near", "--seed", "--pen", "--dpi"]
    static let plain: Set<String> = ["--all", "--json", "--fresh", "--final", "--list", "--noisy", "--texts", "--features", "--plain", "--no-words", "--plotted", "--help"]

    init(_ raw: [String]) throws {
        self.raw = raw
        var files: [String] = [], options: [String: String] = [:], flags = Set<String>(), i = 2
        while i < raw.count {
            let a = raw[i]
            if a.hasPrefix("--") {
                if Self.plain.contains(a) { flags.insert(a) }
                else if Self.valued.contains(a) {
                    guard i + 1 < raw.count, !raw[i + 1].hasPrefix("--") else { throw Stop.usage("\(a) needs something after it.") }
                    i += 1; options[a] = raw[i]
                } else { throw Stop.usage("There is no option \(a).") }
            } else { files.append(a) }
            i += 1
        }
        command = raw.count > 1 ? raw[1] : ""
        self.files = files; self.options = options; self.flags = flags
    }

    func value(_ n: String) -> String? { options[n] }
    func has(_ n: String) -> Bool { flags.contains(n) }

    var page: Int? {
        get throws {
            guard let t = options["--page"] else { return nil }
            guard let n = Int(t), n > 0 else { throw Stop.usage("--page needs a page number, starting at 1.") }
            return n - 1
        }
    }
}

enum Stop: LocalizedError {
    case usage(String), because(String)
    var errorDescription: String? {
        switch self {
        case .usage(let s): s + " Type lintel help to see what there is."
        case .because(let s): s
        }
    }
}

/// Messages for people go here, so that what a command prints can be handed straight to another program.
func say(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
