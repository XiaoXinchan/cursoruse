import Foundation

enum LyricsParser {
    static func parse(_ text: String) -> [LyricLine] {
        let lines = text.components(separatedBy: .newlines)
        var translation: [String] = []
        var romanization: [String] = []

        if let languageLine = lines.first(where: { $0.contains("[language:") }),
           let start = languageLine.range(of: "[language:"),
           let end = languageLine.range(of: "]", range: start.upperBound..<languageLine.endIndex) {
            let encoded = String(languageLine[start.upperBound..<end.lowerBound])
                .replacingOccurrences(of: "[^A-Za-z0-9+/=]", with: "", options: .regularExpression)
            let padded = encoded.padding(toLength: ((encoded.count + 3) / 4) * 4, withPad: "=", startingAt: 0)
            if let data = Data(base64Encoded: padded),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let content = JSONValue.array(object["content"]).isEmpty
                    ? JSONValue.array(JSONValue.dictionary(object["content"])["content"])
                    : JSONValue.array(object["content"])
                for section in content {
                    let dict = JSONValue.dictionary(section)
                    let type = JSONValue.int(dict["type"])
                    let lyricContent = JSONValue.array(dict["lyricContent"])
                    let joined = lyricContent.map { item -> String in
                        if let array = item as? [Any] {
                            return array.map { JSONValue.string($0) }.joined()
                        }
                        return JSONValue.string(item)
                    }
                    if type == 1 { translation = joined }
                    if type == 0 { romanization = joined }
                }
            }
        }

        var result: [LyricLine] = []
        let pattern = #"^\[(\d+),(\d+)\](.*)"#
        let regex = try? NSRegularExpression(pattern: pattern)
        for line in lines {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex?.firstMatch(in: line, range: range),
                  let startRange = Range(match.range(at: 1), in: line),
                  let durationRange = Range(match.range(at: 2), in: line),
                  let textRange = Range(match.range(at: 3), in: line) else { continue }
            let raw = String(line[textRange])
            let cleaned = raw.replacingOccurrences(of: #"<.*?>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            let index = result.count
            result.append(
                LyricLine(
                    id: index,
                    startMs: Int(line[startRange]) ?? 0,
                    durationMs: Int(line[durationRange]) ?? 0,
                    text: cleaned,
                    translated: index < translation.count ? translation[index] : "",
                    romanized: index < romanization.count ? romanization[index] : ""
                )
            )
        }
        return result
    }

    static func lrc(from lines: [LyricLine]) -> String {
        lines.map { line in
            let total = Double(line.startMs) / 1000
            let minutes = Int(total) / 60
            let seconds = total - Double(minutes * 60)
            let stamp = String(format: "[%02d:%05.2f]", minutes, seconds)
            if line.translated.isEmpty {
                return "\(stamp)\(line.text)"
            }
            return "\(stamp)\(line.text)\n\(stamp)\(line.translated)"
        }.joined(separator: "\n")
    }
}
