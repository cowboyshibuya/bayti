import Foundation

nonisolated extension Decimal {
    /// Reads an amount as people type or say it, in English or French: "12,35", "12.35", "€1.234,50",
    /// "12 euros 35", "50 cents". Nil when it's unclear, because a wrong amount is worse than asking again.
    init?(spoken text: String) {
        let text = text.lowercased()
        // Thousands come in threes; anything after a comma or point with one or two digits is cents.
        let number = /(\d{1,3}(?:[.,'’ \u{00A0}\u{202F}]\d{3})+|\d+)(?:[.,](\d{1,2}))?(?![\d]|[.,]\d)/
        let found = text.matches(of: number)
        typealias Match = Regex<(Substring, Substring, Substring?)>.Match
        func value(_ m: Match) -> Decimal? {
            let whole = m.output.1.filter(\.isNumber), part = m.output.2.map { $0.count == 1 ? $0 + "0" : $0 } ?? "00"
            return Decimal(string: "\(whole).\(part)", locale: Locale(identifier: "en_US_POSIX"))
        }
        guard !found.contains(where: { text[..<$0.range.lowerBound].last.map { ".,-−".contains($0) } ?? false }) else { return nil }
        // Digits that didn't fit the pattern mean it wasn't understood.
        let used = found.map { (m: Match) in m.output.0.filter(\.isNumber).count }.reduce(0, +)
        guard used == text.filter(\.isNumber).count, let first = found.first, let amount = value(first) else { return nil }

        let saysCents = text.contains(/\b(cents?|centimes?)\b/)
        switch found.count {
        case 1:
            if saysCents {
                guard first.output.2 == nil else { return nil }
                self = amount / 100
            } else {
                self = amount
            }
        case 2:
            // "12 euros 35", "12 euros and 5 cents"
            let between = text[first.range.upperBound..<found[1].range.lowerBound]
            guard first.output.2 == nil, found[1].output.2 == nil, found[1].output.1.count <= 2, let cents = value(found[1]),
                  between.contains(/€|\$|£|\b(euros?|eur|dollars?|pounds?|francs?|livres?)\b/) else { return nil }
            self = amount + cents / 100
        default: return nil
        }
    }
}
