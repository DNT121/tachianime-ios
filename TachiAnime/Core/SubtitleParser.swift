import Foundation

struct SubtitleCue: Identifiable, Hashable {
    let id = UUID()
    let start: Double
    let end: Double
    let text: String
}

enum SubtitleParser {
    /// Parses WebVTT (.vtt), SubRip (.srt), and SubStation Alpha (.ass/.ssa) subtitle files into timed cues.
    static func parse(_ raw: String) -> [SubtitleCue] {
        let normalized = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        if normalized.contains("[Events]") || normalized.contains("Dialogue:") {
            let assCues = parseASS(normalized)
            if !assCues.isEmpty { return assCues }
        }

        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            guard let timeIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timeLine = lines[timeIdx]
            let parts = timeLine.components(separatedBy: "-->")
            guard parts.count >= 2 else { continue }

            let startStr = parts[0].trimmingCharacters(in: .whitespaces)
            let endToken = parts[1]
                .trimmingCharacters(in: .whitespaces)
                .split(separator: " ")
                .first
                .map(String.init) ?? ""

            guard let start = parseTimestamp(startStr),
                  let end = parseTimestamp(endToken),
                  end > start else { continue }

            let textLines = lines.dropFirst(timeIdx + 1)
            let joined = textLines.joined(separator: "\n")
            let cleaned = stripTags(joined).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                cues.append(SubtitleCue(start: start, end: end, text: cleaned))
            }
        }
        return cues.sorted { $0.start < $1.start }
    }

    private static func parseASS(_ normalized: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let lines = normalized.components(separatedBy: "\n")
        for line in lines {
            guard line.hasPrefix("Dialogue:") else { continue }
            let payload = String(line.dropFirst("Dialogue:".count)).trimmingCharacters(in: .whitespaces)
            // ASS Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
            var fields: [String] = []
            var current = ""
            var commaCount = 0
            for ch in payload {
                if ch == "," && commaCount < 9 {
                    fields.append(current)
                    current = ""
                    commaCount += 1
                } else {
                    current.append(ch)
                }
            }
            fields.append(current)
            guard fields.count >= 10,
                  let start = parseTimestamp(fields[1]),
                  let end = parseTimestamp(fields[2]),
                  end > start else { continue }
            let rawText = fields[9]
                .replacingOccurrences(of: "\\N", with: "\n")
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\h", with: " ")
            let cleaned = stripTags(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                cues.append(SubtitleCue(start: start, end: end, text: cleaned))
            }
        }
        return cues.sorted { $0.start < $1.start }
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let clean = raw.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let parts = clean.split(separator: ":").map(String.init)
        switch parts.count {
        case 3:
            guard let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]) else { return nil }
            return h * 3600.0 + m * 60.0 + s
        case 2:
            guard let m = Double(parts[0]), let s = Double(parts[1]) else { return nil }
            return m * 60.0 + s
        default:
            return nil
        }
    }

    private static func stripTags(_ input: String) -> String {
        input
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\{\\\\[^}]+\\}", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}
