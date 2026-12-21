import Foundation

func expect(_ ok: @autoclosure () -> Bool, _ description: String) {
    guard ok() else { fatalError("failed: " + description) }
    print("ok -", description)
}

var words = Segmenter()
let start = words.accept("こん", final: false, at: 0)
expect(start == [Phrase(id: 0, source: "こん", complete: false)], "first partial appears immediately")
expect(words.accept("こんにちは", final: false, at: 0.3).isEmpty, "rapid edits coalesce")
expect(words.tick(at: 0.9).first?.source == "こんにちは", "latest partial after 0.85s")
expect(words.tick(at: 1.9).first?.complete == true, "quiet period commits phrase")
expect(words.accept("こんにちは", final: false, at: 2.2).isEmpty, "no repeated final while silent")
let next = words.accept("こんにちは。明日は雨です。晴れません。", final: true, at: 3.0)
expect(next.map(\.source) == ["明日は雨です。","晴れません。"], "new Japanese sentences after a pause")
expect(next.map(\.id) == [1,2], "stable IDs")
expect(words.accept("ありがとう！", final: true, at: 4).count == 1, "fresh recognition window")
expect(words.accept("ありがとう！", final: true, at: 5).count == 1, "repeated utterances are allowed")
expect(words.accept("It costs 3.50. Good morning!", final: true, at: 6).count == 2, "decimal point is not a sentence")
let long = String(repeating: "あ", count: 100)
let chunks = words.accept(long, final: true, at: 9)
expect(chunks.count == 3 && chunks.map(\.source).joined() == long, "bound length without losing characters")
var q = TranslationQueue()
for i in 0...50 { q.enqueue(Phrase(id: i, source: "a", complete: false)) }
q.enqueue(Phrase(id: 50, source: "b", complete: true))
expect(q.count == 10 && q.pop()?.id == 41, "slow devices get a bounded queue")
while q.count > 1 { _ = q.pop() }
expect(q.pop()?.source == "b", "latest revision wins")
expect(BrowserAddress.resolve(" youtube.com/live ")?.host == "youtube.com", "bare domain")
expect(BrowserAddress.resolve("https://example.com/a?token=x%20y")?.query == "token=x%20y", "preserve direct links")
expect(BrowserAddress.resolve("日本のラジオ")?.host == "www.bing.com", "keyword search")
for text in ["file:///tmp/local", "javascript:alert(1)", "data:text/html,hello", "https://abc:xyz@foo.bar", ""] {
    expect(BrowserAddress.resolve(text) == nil, "reject unsupported address")
}
