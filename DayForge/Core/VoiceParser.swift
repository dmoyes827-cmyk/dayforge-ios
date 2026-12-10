import Foundation

/// Lightweight natural-language date/time resolver (no network, no model). Testable with an injected clock.
enum DateHints {
    private static let weekdays = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4,
                                   "thursday": 5, "friday": 6, "saturday": 7]

    private static let stripPattern: String = {
        let days = weekdays.keys.joined(separator: "|")
        let words = "day after tomorrow|tomorrow|today|tonight|\(days)|noon|this morning|this afternoon|this evening|morning|afternoon|evening|eod|end of day|next week|\\d{1,2}(?::\\d{2})?\\s*(?:am|pm|a\\.m\\.|p\\.m\\.)|\\d{1,2}:\\d{2}|\\d+\\s+(?:days?|weeks?)"
        return "(?:\\b(?:by|on|at|before|due|this|next|in)\\s+)*\\b(?:\(words))\\b"
    }()

    static func resolve(_ text: String, now: Date, calendar: Calendar = .current) -> Date? {
        let lower = text.lowercased()
        var dayOffset: Int?
        var hour: Int?
        var minute = 0

        if lower.contains("day after tomorrow") {
            dayOffset = 2
        } else if lower.contains("tomorrow") {
            dayOffset = 1
        } else if lower.contains("today") || lower.contains("tonight") {
            dayOffset = 0
        } else if let match = firstGroups(#"\bin\s+(\d+)\s+(day|days|week|weeks)\b"#, in: lower),
                  let count = Int(match[0]) {
            dayOffset = match[1].hasPrefix("week") ? count * 7 : count
        } else if lower.contains("next week") {
            let weekday = calendar.component(.weekday, from: now)
            let untilMonday = (2 - weekday + 7) % 7
            dayOffset = untilMonday == 0 ? 7 : untilMonday
        } else if let match = firstGroups(#"\b(?:(next|this|on)\s+)?(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b"#, in: lower),
                  let target = weekdays[match[1]] {
            let current = calendar.component(.weekday, from: now)
            var delta = (target - current + 7) % 7
            if delta == 0 { delta = 7 }
            dayOffset = delta
        } else if lower.contains("end of week") || lower.contains("end of the week") {
            let current = calendar.component(.weekday, from: now)
            let delta = (6 - current + 7) % 7
            dayOffset = delta == 0 ? 0 : delta
        }

        if let match = firstGroups(#"\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)"#, in: lower),
           var h = Int(match[0]), h >= 1, h <= 12 {
            let isPM = match[2].hasPrefix("p")
            if h == 12 { h = isPM ? 12 : 0 } else if isPM { h += 12 }
            hour = h
            minute = Int(match[1]) ?? 0
        } else if let match = firstGroups(#"\bat\s+(\d{1,2})(?::(\d{2}))?\b"#, in: lower),
                  var h = Int(match[0]), h >= 1, h <= 23 {
            if h <= 6 { h += 12 }
            hour = h
            minute = Int(match[1]) ?? 0
        } else if lower.contains("noon") {
            hour = 12
        } else if lower.contains("morning") {
            hour = 9
        } else if lower.contains("afternoon") {
            hour = 14
        } else if lower.contains("tonight") {
            hour = 19
        } else if lower.contains("evening") {
            hour = 18
        } else if lower.contains("eod") || lower.contains("end of day") {
            hour = 17
        }

        guard dayOffset != nil || hour != nil else { return nil }

        let startOfToday = calendar.startOfDay(for: now)
        var offset = dayOffset ?? 0
        let useHour = hour ?? 17
        func build(_ days: Int) -> Date? {
            guard let day = calendar.date(byAdding: .day, value: days, to: startOfToday) else { return nil }
            return calendar.date(bySettingHour: useHour, minute: minute, second: 0, of: day)
        }
        var result = build(offset)
        // A bare time that already passed today means tomorrow.
        if dayOffset == nil, let r = result, r < now {
            offset = 1
            result = build(offset)
        }
        return result
    }

    /// Removes recognized date/time phrases from a title.
    static func strip(from text: String) -> String {
        var output = replace(stripPattern, in: text, with: "")
        output = replace(#"\b(?:by|on|at)\s+\d{1,2}(?::\d{2})?\b"#, in: output, with: "")
        return collapse(output)
    }

    static func collapse(_ text: String) -> String {
        var output = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        output = output.trimmingCharacters(in: CharacterSet(charactersIn: " ,.-;:"))
        for dangling in [" by", " on", " at", " before", " due", " in", " for", " and"] where output.lowercased().hasSuffix(dangling) {
            output = String(output.dropLast(dangling.count))
        }
        return output.trimmingCharacters(in: CharacterSet(charactersIn: " ,.-;:"))
    }

    static func firstGroups(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : ns.substring(with: range)
        }
    }

    static func replace(_ pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
    }
}

struct VoiceIntent: Identifiable, Hashable {
    enum Kind: String { case task, followUp, invoice }

    var id = UUID()
    var kind: Kind
    var title: String
    var dueDate: Date?
    var clientName: String?
    var amount: Double?
    var priority: Int = 1
    var durationMinutes: Int = 30
}

/// Turns a spoken or typed brain-dump into structured tasks, client follow-ups and invoice drafts.
struct VoiceParser {
    var calendar: Calendar = .current

    private static let verbs = "call|email|text|invoice|bill|send|follow|book|schedule|pay|buy|review|prepare|finish|draft|remind|check|order|write|update|plan|meet"
    private static let stopWords: Set<String> = ["for", "about", "regarding", "re", "due", "by", "on", "at", "tomorrow", "today", "next",
                                                 "this", "in", "with", "of", "and", "to", "that", "after", "before", "tonight", "asap", "urgent", "so"]
    private static let fillers: Set<String> = ["to", "for", "the", "a", "an", "client", "customer", "with", "up"]

    func parse(_ transcript: String, now: Date = Date()) -> [VoiceIntent] {
        segments(transcript).compactMap { parseSegment($0, now: now) }
    }

    func segments(_ transcript: String) -> [String] {
        let pattern = #"(?<!\d)[.!?;\n]+|[.!?;\n]+(?!\d)|\b(?:and then|after that|then|also)\b|\band\b(?=\s+(?:"# + Self.verbs + #")\b)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [transcript] }
        let ns = transcript as NSString
        var parts: [String] = []
        var location = 0
        for match in regex.matches(in: transcript, range: NSRange(location: 0, length: ns.length)) {
            parts.append(ns.substring(with: NSRange(location: location, length: match.range.location - location)))
            location = match.range.location + match.range.length
        }
        parts.append(ns.substring(from: location))
        return parts
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ,\t")) }
            .filter { $0.split(separator: " ").count >= 2 }
    }

    private func parseSegment(_ segment: String, now: Date) -> VoiceIntent? {
        let lower = segment.lowercased()
        let due = DateHints.resolve(lower, now: now, calendar: calendar)
        let priority = lower.contains("urgent") || lower.contains("asap") ? 3
            : (lower.contains("important") || lower.contains("high priority") || lower.contains("critical") ? 2 : 1)

        var duration = 30
        if let match = DateHints.firstGroups(#"\bfor\s+(\d+)\s*(minutes?|mins?|hours?|hrs?)\b"#, in: lower), let value = Int(match[0]) {
            duration = match[1].hasPrefix("h") ? value * 60 : value
            duration = max(5, min(duration, 480))
        }

        let tokens = segment.split(separator: " ").map(String.init)
        let lowerTokens = tokens.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }

        if let index = lowerTokens.firstIndex(where: { $0 == "invoice" || $0 == "bill" }) {
            let client = clientName(tokens: tokens, lowerTokens: lowerTokens, after: index)
            let title = client.map { "Invoice \($0)" } ?? "Invoice draft"
            return VoiceIntent(kind: .invoice, title: title, dueDate: due, clientName: client,
                               amount: amount(in: lower), priority: priority, durationMinutes: 15)
        }

        if let trigger = followUpTrigger(lowerTokens) {
            if let client = clientName(tokens: tokens, lowerTokens: lowerTokens, after: trigger.endIndex) {
                let verb = trigger.verb
                return VoiceIntent(kind: .followUp, title: "\(verb) \(client)", dueDate: due, clientName: client,
                                   priority: priority, durationMinutes: duration)
            }
        }

        let title = cleanTitle(segment)
        guard title.count >= 2 else { return nil }
        return VoiceIntent(kind: .task, title: title, dueDate: due, priority: priority, durationMinutes: duration)
    }

    private func followUpTrigger(_ lowerTokens: [String]) -> (endIndex: Int, verb: String)? {
        for (i, token) in lowerTokens.enumerated() {
            if token == "follow", i + 2 < lowerTokens.count, lowerTokens[i + 1] == "up", lowerTokens[i + 2] == "with" { return (i + 2, "Follow up with") }
            if token == "followup", i + 1 < lowerTokens.count, lowerTokens[i + 1] == "with" { return (i + 1, "Follow up with") }
            if token == "check", i + 2 < lowerTokens.count, lowerTokens[i + 1] == "in", lowerTokens[i + 2] == "with" { return (i + 2, "Check in with") }
            if ["call", "email", "text", "message", "ping"].contains(token) { return (i, token.capitalized) }
        }
        return nil
    }

    private func clientName(tokens: [String], lowerTokens: [String], after index: Int) -> String? {
        var words: [String] = []
        var cursor = index + 1
        while cursor < tokens.count, words.isEmpty, Self.fillers.contains(lowerTokens[cursor]) { cursor += 1 }
        while cursor < tokens.count, words.count < 3 {
            let lower = lowerTokens[cursor]
            if lower.isEmpty || Self.stopWords.contains(lower) || lower.contains(where: \.isNumber) || tokens[cursor].hasPrefix("$") { break }
            words.append(tokens[cursor].trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?")))
            if tokens[cursor].hasSuffix(",") { break }
            cursor += 1
        }
        guard !words.isEmpty else { return nil }
        return words.map { $0.first?.isUppercase == true ? $0 : $0.capitalized }.joined(separator: " ")
    }

    private func amount(in lower: String) -> Double? {
        let patterns = [#"\$\s?(\d[\d,]*(?:\.\d{1,2})?)(k)?"#,
                        #"(\d[\d,]*(?:\.\d{1,2})?)\s*(k)?\s*(?:dollars|bucks|usd)"#,
                        #"\bfor\s+(\d[\d,]*(?:\.\d{1,2})?)()\b"#]
        for pattern in patterns {
            if let groups = DateHints.firstGroups(pattern, in: lower),
               let value = Double(groups[0].replacingOccurrences(of: ",", with: "")) {
                return groups.count > 1 && groups[1].lowercased() == "k" ? value * 1000 : value
            }
        }
        return nil
    }

    private func cleanTitle(_ segment: String) -> String {
        var text = segment
        text = DateHints.replace(#"^(?:(?:please|hey|ok|okay|and|also|so|um|uh)\s+)*(?:remind me to|remind me|i need to|i have to|i should|i must|don'?t forget to|make sure to|make sure i|add a task to|add task|task:|todo:|to do:)\s+"#,
                                 in: text, with: "")
        text = DateHints.replace(#"\bfor\s+\d+\s*(?:minutes?|mins?|hours?|hrs?)\b"#, in: text, with: "")
        text = DateHints.strip(from: text)
        guard let first = text.first else { return "" }
        return first.uppercased() + text.dropFirst()
    }
}
