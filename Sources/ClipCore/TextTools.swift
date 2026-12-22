import Foundation

/// Finds and removes the parts of a link that only track you. Works on the text alone and never opens the link.
public struct LinkCleaner: Decodable, Sendable {
    let any: [String]
    let hosts: [String: [String]]

    public init(json: Data) throws { self = try JSONDecoder().decode(LinkCleaner.self, from: json) }

    public struct Parameter: Identifiable, Sendable {
        public let id: Int
        public let name, value: String
        public let isTracker: Bool
    }
    public struct Parts: Sendable {
        public let host, path: String
        public let parameters: [Parameter]
        public let clean: String
        public var hasTrackers: Bool { parameters.contains(where: \.isTracker) }
    }

    public func parts(of link: String) -> Parts? {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var url = URLComponents(string: text.lowercased().hasPrefix("www.") ? "https://" + text : text), let host = url.host else { return nil }
        let raw = url.percentEncodedQueryItems ?? []
        let parameters = zip(raw.indices, raw).map { i, item in
            Parameter(id: i, name: item.name.removingPercentEncoding ?? item.name,
                      value: (item.value ?? "").removingPercentEncoding ?? item.value ?? "", isTracker: isTracker(item.name, host: host))
        }
        let path = url.path + (url.fragment.map { "#" + $0 } ?? "")
        guard parameters.contains(where: \.isTracker) else { return Parts(host: host, path: path, parameters: parameters, clean: text) }
        let kept = zip(raw, parameters).filter { !$1.isTracker }.map(\.0)
        url.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return Parts(host: host, path: path, parameters: parameters, clean: url.string ?? text)
    }

    func isTracker(_ name: String, host: String) -> Bool {
        let name = name.lowercased(), host = host.lowercased()
        let rules = any + hosts.filter { host == $0.key || host.hasSuffix("." + $0.key) }.flatMap(\.value)
        return rules.contains { $0.hasSuffix("*") ? name.hasPrefix($0.dropLast()) : name == $0 }
    }
}

/// Phone numbers, addresses, dates and links inside a longer text, so each can be copied by itself.
public struct TextDetail: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case email, phone, date, link, address }
    public let kind: Kind
    public let value: String
    public var id: String { kind.rawValue + value }

    public static func find(in text: String, limit: Int = 8) -> [TextDetail] {
        let types: NSTextCheckingResult.CheckingType = [.phoneNumber, .date, .link, .address]
        guard let detector = try? NSDataDetector(types: types.rawValue) else { return [] }
        let sample = String(text.prefix(20_000)), whole = sample.trimmingCharacters(in: .whitespacesAndNewlines)
        var found: [TextDetail] = []
        detector.enumerateMatches(in: sample, range: NSRange(sample.startIndex..., in: sample)) { match, _, stop in
            guard let match, let range = Range(match.range, in: sample) else { return }
            var value = String(sample[range])
            let kind: Kind
            switch match.resultType {
            case .phoneNumber: kind = .phone
            case .date: kind = .date
            case .address: kind = .address; value = value.replacingOccurrences(of: "\n", with: ", ")
            default:
                kind = match.url?.scheme == "mailto" ? .email : .link
                if kind == .email { value = value.replacingOccurrences(of: "mailto:", with: "") }
            }
            let detail = TextDetail(kind: kind, value: value)
            if value != whole, !found.contains(detail) { found.append(detail) }
            if found.count >= limit { stop.pointee = true }
        }
        return found
    }
}

public struct TextCount: Equatable, Sendable {
    public let words, characters, lines: Int
    public init(_ text: String) {
        var words = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in words += 1 }
        self.words = words
        characters = text.count
        lines = text.isEmpty ? 0 : text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
    }
}
