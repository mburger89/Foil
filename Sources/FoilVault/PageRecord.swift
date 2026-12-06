import FoilCore
import Foundation

/// What the index keeps of one page file, read from the file.
struct PageRecord {
    let title: String
    let size: Int
    let modified: Double
    let readable: Bool
    /// JSON of `[String: FrontMatterValue]`, keys sorted.
    let frontMatter: String
    let links: [String]
    /// The plain text: each block's text in document order, one per line. Empty for an unreadable page.
    let body: String

    /// `nil` when the file cannot be read (gone, or no permission).
    init?(path: String, url: URL) {
        guard let file = try? PageFile.read(url) else { return nil }
        let name = path.split(separator: "/").last.map(String.init) ?? path
        title = String(name.dropLast(3)).precomposedStringWithCanonicalMapping
        size = file.data.count
        modified = file.fingerprint.modified.timeIntervalSince1970
        guard let page = try? Page(data: file.data) else {
            // Not UTF-8 (`PageError.notUTF8`): a title and nothing else.
            readable = false
            frontMatter = StoredFrontMatter.encode([:])
            links = []
            body = ""
            return
        }
        readable = true
        var values: [String: FrontMatterValue] = [:]
        for key in page.frontMatter.keys { values[key] = page.frontMatter[key] }
        frontMatter = StoredFrontMatter.encode(values)

        var lines: [String] = []
        var destinations: [String] = []
        let folder = path.split(separator: "/").dropLast().map(String.init)
        for (block, _) in page.flattened {
            if case .image(let alt, _) = block.kind { lines.append(alt) } else { lines.append(block.text.string) }
            for run in block.text.runs {
                if let link = run.link, let target = Self.target(of: link, from: folder), !destinations.contains(target) {
                    destinations.append(target)
                }
            }
        }
        links = destinations
        body = lines.joined(separator: "\n")
    }

    /// The vault-relative path a relative `.md` link points at, or `nil` for any other link or one that leaves the
    /// vault. `folder` is the linking page's folder, one component per element.
    static func target(of destination: String, from folder: [String]) -> String? {
        if destination.hasPrefix("/") || destination.hasPrefix("#") || destination.hasPrefix("\\") { return nil }
        if hasScheme(destination) { return nil }
        let withoutFragment = destination.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
        let decoded = String(withoutFragment).removingPercentEncoding ?? String(withoutFragment)
        guard decoded.lowercased().hasSuffix(".md") else { return nil }
        var stack = folder
        for component in decoded.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".": continue
            case "..":
                if stack.isEmpty { return nil }
                stack.removeLast()
            default: stack.append(String(component))
            }
        }
        return stack.isEmpty ? nil : stack.joined(separator: "/")
    }

    /// `scheme:` per RFC 3986: a letter, then letters, digits, `+`, `-` or `.`, then a colon.
    private static func hasScheme(_ text: String) -> Bool {
        guard let colon = text.firstIndex(of: ":"), let first = text.first, first.isASCII, first.isLetter else { return false }
        return text[..<colon].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }
    }
}

/// JSON for front matter. `FrontMatterValue` is not `Codable` (FoilCore stays unchanged), so it goes through a local
/// type: `{"title": "x"}` for a string, `{"tags": ["a", "b"]}` for a list.
enum StoredFrontMatter {
    private enum Stored: Codable {
        case string(String)
        case list([String])

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                self = .string(text)
            } else {
                self = .list(try container.decode([String].self))
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .string(let text): try container.encode(text)
            case .list(let items): try container.encode(items)
            }
        }
    }

    static func encode(_ values: [String: FrontMatterValue]) -> String {
        let stored = values.mapValues { value -> Stored in
            switch value {
            case .string(let text): .string(text)
            case .list(let items): .list(items)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(stored) else { return "{}" }
        return String(bytes: data, encoding: .utf8) ?? "{}"
    }

    static func decode(_ json: String) -> [String: FrontMatterValue] {
        guard let stored = try? JSONDecoder().decode([String: Stored].self, from: Data(json.utf8)) else { return [:] }
        return stored.mapValues { value in
            switch value {
            case .string(let text): .string(text)
            case .list(let items): .list(items)
            }
        }
    }
}
