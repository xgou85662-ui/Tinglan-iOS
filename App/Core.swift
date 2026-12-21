import Foundation

enum SourceLanguage: String, CaseIterable, Identifiable {
    case japanese = "ja-JP", english = "en-US", korean = "ko-KR", french = "fr-FR", spanish = "es-ES", german = "de-DE"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .japanese: return "日语"
        case .english: return "英语"
        case .korean: return "韩语"
        case .french: return "法语"
        case .spanish: return "西班牙语"
        case .german: return "德语"
        }
    }
    var code: String { String(rawValue.prefix(2)) }
    var language: Locale.Language { Locale.Language(identifier: code) }
    var locale: Locale { Locale(identifier: rawValue) }
    static let target = Locale.Language(identifier: "zh-Hans")
}

enum InputMode: String, CaseIterable, Identifiable {
    case playback, captions, microphone
    var id: String { rawValue }
    var title: String {
        switch self {
        case .playback: return "网页声音"
        case .captions: return "网页字幕"
        case .microphone: return "麦克风"
        }
    }
    var symbol: String {
        switch self {
        case .playback: return "speaker.wave.2"
        case .captions: return "captions.bubble"
        case .microphone: return "mic"
        }
    }
    var explanation: String {
        switch self {
        case .playback: return "读取此 App 可捕获的声音。需允许系统录屏，画面立即丢弃。"
        case .captions: return "读取播放器的字幕轨或已显示的原文字幕。无需录屏或开麦。"
        case .microphone: return "识别扬声器外放和周围声音。请摘下耳机，在安静环境使用。"
        }
    }
}

enum BrowserAddress {
    static func resolve(_ entry: String) -> URL? {
        let input = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return nil }
        let first = String(input.prefix { !"/?#".contains($0) })
        let explicit = input.contains("://") && first.hasSuffix(":")
        let port = first.split(separator: ":").last.flatMap { Int($0) } != nil
        if first.contains(":"), !port, !["http:", "https:"].contains(first.lowercased()) { return nil }
        let domain = !first.contains(where: \.isWhitespace) && (first.contains(".") || first == "localhost" || port)
        if explicit || domain {
            guard let url = URL(string: explicit ? input : "https://" + input),
                  isWeb(url), url.user == nil, url.password == nil,
                  let host = url.host, !host.isEmpty, !host.contains(" ") else { return nil }
            return url
        }
        var search = URLComponents(string: "https://www.bing.com/search")
        search?.queryItems = [.init(name: "q", value: input)]
        return search?.url
    }

    static func isWeb(_ url: URL) -> Bool {
        ["https", "http"].contains(url.scheme?.lowercased() ?? "")
    }
}

struct Phrase: Equatable {
    let id: Int
    let source: String
    let complete: Bool
}

// Convert revisions of a running transcription into sentences with stable IDs.
// A final result closes one recognizer window. Quiet periods may close phrases
// within the window, even when the recognizer never supplies punctuation.
struct Segmenter {
    private(set) var id = 0
    private(set) var draft = ""
    private var full = ""
    private var consumed = ""
    private var lastEdit = -Double.infinity
    private var lastDispatch = -Double.infinity
    private var sent = ""
    private let stops = Set<Character>("。！？!?\n")
    private let breaks = Set<Character>("、，,;； ")
    private let interval: Double = 0.85

    mutating func accept(_ value: String, final: Bool, at now: Double) -> [Phrase] {
        var result: [Phrase] = []
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            if final { return closeWindow() }
            return []
        }
        if !consumed.isEmpty, !value.hasPrefix(consumed) {
            // Speech can revise punctuation in a prefix already displayed.
            let common = zip(value, consumed).prefix { $0 == $1 }.count
            if common > 0 && common >= consumed.count - 3 {
                consumed = String(value.prefix(common))
                let rest = value.dropFirst(common)
                consumed += String(rest.prefix { $0.isPunctuation || $0.isWhitespace })
            } else {
                consumed = ""
            }
        }
        if value != full { lastEdit = now }
        full = value
        var rest = String(full.dropFirst(consumed.count))
        while let length = boundary(in: rest) {
            let piece = String(rest.prefix(length))
            draft = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if let phrase = finishDraft() { result.append(phrase) }
            consumed += piece
            rest = String(rest.dropFirst(length))
        }
        draft = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        if final { result += closeWindow() } else { result += tick(at: now) }
        return result
    }

    private func boundary(in text: String) -> Int? {
        let chars = Array(text)
        let limit = chars.prefix(32).contains { !$0.isASCII } ? 42 : 92
        var soft = 0
        for (i, ch) in chars.enumerated() {
            let hasNext = i + 1 < chars.count
            if stops.contains(ch) || (ch == "." && hasNext && chars[i + 1].isWhitespace) {
                if hasNext && !stops.contains(chars[i + 1]) { return i + 1 }
            }
            if i >= limit / 2 && breaks.contains(ch) { soft = i + 1 }
            if i + 1 >= limit { return soft > 0 ? soft : i + 1 }
        }
        return nil
    }

    mutating func tick(at now: Double) -> [Phrase] {
        guard !draft.isEmpty else { return [] }
        let terminal = draft.last.map { stops.contains($0) || $0 == "." } ?? false
        if now - lastEdit >= (terminal ? 0.45 : 1.45) {
            consumed = full
            return finishDraft().map { [$0] } ?? []
        }
        guard draft != sent, now - lastDispatch >= interval else { return [] }
        lastDispatch = now
        sent = draft
        return [Phrase(id: id, source: draft, complete: false)]
    }

    private mutating func finishDraft() -> Phrase? {
        defer { draft = ""; sent = ""; lastDispatch = -.infinity }
        guard draft.contains(where: { !$0.isPunctuation && !$0.isWhitespace }) else { return nil }
        defer { id += 1 }
        return Phrase(id: id, source: draft, complete: true)
    }

    mutating func closeWindow() -> [Phrase] {
        defer { consumed = ""; full = "" }
        return finishDraft().map { [$0] } ?? []
    }
}

// Coalesce edits for the same sentence. Bound the backlog on slow or hot devices.
struct TranslationQueue {
    private var pending: [Phrase] = []
    var count: Int { pending.count }
    mutating func enqueue(_ item: Phrase) {
        if let index = pending.firstIndex(where: { $0.id == item.id }) {
            pending[index] = item
        } else {
            if pending.count >= 10 { pending.removeFirst() }
            pending.append(item)
        }
    }
    mutating func pop() -> Phrase? {
        pending.isEmpty ? nil : pending.removeFirst()
    }
}
