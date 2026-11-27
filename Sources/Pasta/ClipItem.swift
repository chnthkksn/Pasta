import Foundation
import CryptoKit

enum ClipKind: String, Codable {
    case text, richText, image, files
}

struct ClipItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: ClipKind
    /// Plain-text representation (file paths for `.files`, empty for images).
    var text: String = ""
    var rtf: Data?
    var imageFile: String?
    var imageWidth: Int?
    var imageHeight: Int?
    var filePaths: [String] = []
    var sourceBundleID: String?
    var sourceAppName: String?
    var created: Date = Date()
    var lastUsed: Date = Date()
    var pinned: Bool = false
    var contentHash: String

    var isTextual: Bool { kind == .text || kind == .richText }

    var isLink: Bool {
        guard isTextual else { return false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.contains(where: { $0.isWhitespace }), t.count < 4096,
              let url = URL(string: t), let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https", "ftp", "mailto"].contains(scheme)
    }

    var title: String {
        switch kind {
        case .image:
            if let w = imageWidth, let h = imageHeight { return "Image \(w)×\(h)" }
            return "Image"
        case .files:
            let names = filePaths.map { ($0 as NSString).lastPathComponent }
            return names.count == 1 ? names[0] : "\(names.count) files: " + names.prefix(3).joined(separator: ", ")
        case .text, .richText:
            let firstLine = text.prefix(400)
                .split(whereSeparator: \.isNewline)
                .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
            let trimmed = firstLine.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? "(whitespace)" : String(trimmed.prefix(200))
        }
    }

    static func hash(_ parts: String...) -> String {
        hash(data: Data(parts.joined(separator: "\u{1F}").utf8))
    }

    static func hash(data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
