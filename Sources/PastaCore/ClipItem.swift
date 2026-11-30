import CryptoKit
import Foundation

public enum ClipKind: String, Codable, Sendable {
    case text, richText, image, files
}

public struct ClipItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var kind: ClipKind
    /// Plain-text representation (file paths for `.files`, empty for images).
    public var text: String
    public var rtf: Data?
    public var imageFile: String?
    public var imageWidth: Int?
    public var imageHeight: Int?
    public var filePaths: [String]
    public var sourceBundleID: String?
    public var sourceAppName: String?
    public var created: Date
    public var lastUsed: Date
    public var pinned: Bool
    public var contentHash: String

    public init(id: UUID = UUID(), kind: ClipKind, text: String = "", rtf: Data? = nil,
                imageFile: String? = nil, imageWidth: Int? = nil, imageHeight: Int? = nil,
                filePaths: [String] = [], sourceBundleID: String? = nil, sourceAppName: String? = nil,
                created: Date = Date(), lastUsed: Date = Date(), pinned: Bool = false, contentHash: String) {
        self.id = id
        self.kind = kind
        self.text = text
        self.rtf = rtf
        self.imageFile = imageFile
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.filePaths = filePaths
        self.sourceBundleID = sourceBundleID
        self.sourceAppName = sourceAppName
        self.created = created
        self.lastUsed = lastUsed
        self.pinned = pinned
        self.contentHash = contentHash
    }

    public var isTextual: Bool { kind == .text || kind == .richText }

    public var isLink: Bool {
        // Size check first: it's O(1), while trimming and scanning a multi-MB clip runs per keystroke.
        guard isTextual, text.utf8.count < 4096 else { return false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.contains(where: { $0.isWhitespace }),
              let url = URL(string: t), let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https", "ftp", "mailto"].contains(scheme)
    }

    public var title: String {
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

    public static func hash(_ parts: String...) -> String {
        hash(data: Data(parts.joined(separator: "\u{1F}").utf8))
    }

    public static func hash(data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
