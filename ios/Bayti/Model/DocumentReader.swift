import ImageIO
import PDFKit
import UIKit
import Vision

/// Turns pictures into a PDF and reads what's in it. Everything happens on the phone.
nonisolated enum DocumentReader {
    enum Problem: LocalizedError {
        case unreadable, tooBig
        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "This file can't be opened. Try a PDF or a picture.")
            case .tooBig: String(localized: "This file is too big. The limit is 25 MB.")
            }
        }
    }

    struct Result: Sendable {
        let pdf: Data
        let pages: Int
        let text: String
    }

    /// One picture per page, or a single PDF.
    @concurrent static func read(_ files: [Data]) async throws -> Result {
        let pdf = if files.count == 1, files[0].starts(with: Data("%PDF".utf8)) { files[0] } else { try makePDF(files) }
        guard pdf.count <= 25 * 1024 * 1024 else { throw Problem.tooBig }
        guard let document = PDFDocument(data: pdf), document.pageCount > 0 else { throw Problem.unreadable }
        return Result(pdf: pdf, pages: document.pageCount, text: String(await text(in: document).prefix(20_000)))
    }

    private static func makePDF(_ images: [Data]) throws -> Data {
        let pages = try images.map { data in
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                            kCGImageSourceThumbnailMaxPixelSize: 2200]
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.6), let page = UIImage(data: jpeg)
            else { throw Problem.unreadable }
            return page
        }
        guard !pages.isEmpty else { throw Problem.unreadable }
        return UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            for page in pages {
                let box = CGRect(x: 0, y: 0, width: 595, height: 595 * page.size.height / page.size.width)
                context.beginPage(withBounds: box, pageInfo: [:])
                page.draw(in: box)
            }
        }
    }

    private static func text(in document: PDFDocument) async -> String {
        // Most PDFs already contain their text; scans don't.
        if let text = document.string, text.count(where: \.isLetter) > 40 { return text }
        var out: [String] = []
        for i in 0..<min(document.pageCount, 10) {
            guard let image = document.page(at: i)?.thumbnail(of: CGSize(width: 1700, height: 2400), for: .mediaBox).cgImage else { continue }
            var request = RecognizeTextRequest()
            request.recognitionLanguages = [Locale.Language(identifier: "fr-FR"), Locale.Language(identifier: "en-US")]
            guard let found = try? await request.perform(on: image) else { continue }
            out.append(lines(found.compactMap { o in o.topCandidates(1).first.map { ($0.string, o.boundingBox.cgRect) } }))
        }
        return out.joined(separator: "\n")
    }

    /// Puts pieces that sit side by side back on one line, so "Total" stays with its amount.
    private static func lines(_ pieces: [(text: String, box: CGRect)]) -> String {
        var rows: [[(text: String, box: CGRect)]] = []
        for piece in pieces.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let last = rows.last?.first, abs(last.box.midY - piece.box.midY) < min(last.box.height, piece.box.height) / 2 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }.joined(separator: "\n")
    }
}

/// What the text of a document says, as far as it can be told with confidence. Only ever a suggestion.
nonisolated struct DocumentFacts: Equatable, Sendable {
    var title: String?
    var category = DocumentCategory.other
    var amount: Decimal?
    var due: Date?

    init(_ text: String, knownNames: [String] = []) {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let plain = lines.map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en")).replacingOccurrences(of: "’", with: "'") }
        let all = plain.joined(separator: "\n")

        category = Self.categories.first { $0.words.contains { Self.has($0, in: all) } }?.category ?? .other
        amount = Self.amount(plain)
        due = Self.due(plain)
        title = knownNames.first { name in
            Self.has(name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en")), in: all)
        } ?? lines.first { line in line.count(where: \.isLetter) >= 3 && line.count(where: \.isLetter) > line.count(where: \.isNumber) }
            .map { String($0.prefix(60)) }
    }

    private static func has(_ word: String, in text: String) -> Bool {
        text.range(of: "\\b\(NSRegularExpression.escapedPattern(for: word))\\b", options: .regularExpression) != nil
    }

    // The first match wins, so the most telling words come first.
    private static let categories: [(category: DocumentCategory, words: [String])] = [
        (.identity, ["passeport", "passport", "carte nationale d'identite", "identity card", "titre de sejour", "residence permit"]),
        (.vehicle, ["certificat d'immatriculation", "carte grise", "controle technique", "vehicle registration"]),
        (.tax, ["avis d'impot", "impot sur le revenu", "taxe fonciere", "tax return", "income tax"]),
        (.invoice, ["facture", "invoice", "receipt", "net a payer", "amount due"]),
        (.insurance, ["attestation d'assurance", "assurance", "insurance", "assureur"]),
        (.contract, ["contrat", "contract", "contrat de location", "bail", "lease", "tenancy agreement"]),
        (.health, ["ordonnance", "prescription", "docteur", "vaccination", "mutuelle", "laboratoire"]),
        (.school, ["ecole", "school", "college", "lycee", "bulletin scolaire", "cantine"]),
    ]

    private static let totals = ["net a payer", "montant a payer", "reste a payer", "total a payer", "montant du", "amount due", "balance due", "total due",
                                 "total ttc", "montant ttc", "montant preleve", "grand total", "total"]

    /// The amount on the line that says it's the total. Without such a line there is no guess.
    private static func amount(_ lines: [String]) -> Decimal? {
        for word in totals {
            for (i, line) in lines.enumerated().reversed() where has(word, in: line) && !line.contains("total ht") && !line.contains("subtotal") {
                if let found = amounts(in: line).last ?? (i + 1 < lines.count ? amounts(in: lines[i + 1]).first : nil), found > 0 { return found }
            }
        }
        return nil
    }

    private static func amounts(in line: String) -> [Decimal] {
        line.matches(of: /(?:^|[^\d.,\/])(\d{1,3}(?:[ .,\u{A0}\u{202F}]\d{3})+|\d+)[.,](\d{2})(?![\d.,\/]\d|\d)/).compactMap {
            Decimal(string: $0.1.filter(\.isNumber) + "." + $0.2, locale: Locale(identifier: "en_US_POSIX"))
        }
    }

    private static let dueWords = ["date limite de paiement", "a payer avant", "a regler avant", "date d'echeance", "echeance", "date de prelevement",
                                   "sera preleve", "payable avant", "due date", "payment due", "due by", "pay by", "due on", "due"]
    private static let months = ["janvier": 1, "fevrier": 2, "mars": 3, "avril": 4, "mai": 5, "juin": 6, "juillet": 7, "aout": 8, "septembre": 9,
                                 "octobre": 10, "novembre": 11, "decembre": 12, "january": 1, "february": 2, "march": 3, "april": 4, "may": 5, "june": 6,
                                 "july": 7, "august": 8, "september": 9, "october": 10, "november": 11, "december": 12]

    private static func due(_ lines: [String]) -> Date? {
        for word in dueWords {
            for (i, line) in lines.enumerated() {
                guard let spot = line.range(of: "\\b\(word)\\b", options: .regularExpression) else { continue }
                if let found = date(in: String(line[spot.upperBound...])) ?? (i + 1 < lines.count ? date(in: lines[i + 1]) : nil) { return found }
            }
        }
        return nil
    }

    private static func date(in line: String) -> Date? {
        func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = .current
            let parts = DateComponents(year: y < 100 ? 2000 + y : y, month: m, day: d, hour: 12)
            guard let date = cal.date(from: parts), cal.component(.day, from: date) == d, cal.component(.month, from: date) == m else { return nil }
            return date
        }
        if let m = line.firstMatch(of: /\b(\d{4})-(\d{2})-(\d{2})\b/) { return make(Int(m.1)!, Int(m.2)!, Int(m.3)!) }
        // Day first, unless that can't be.
        if let m = line.firstMatch(of: /\b(\d{1,2})[\/.\-](\d{1,2})[\/.\-](\d{4}|\d{2})\b/) {
            let a = Int(m.1)!, b = Int(m.2)!, y = Int(m.3)!
            return make(y, b, a) ?? make(y, a, b)
        }
        if let m = line.firstMatch(of: /\b(\d{1,2})(?:er|st|nd|rd|th)? ([a-z]+)\.? (\d{4})\b/), let month = months[String(m.2)] { return make(Int(m.3)!, month, Int(m.1)!) }
        if let m = line.firstMatch(of: /\b([a-z]+) (\d{1,2})(?:st|nd|rd|th)?,? (\d{4})\b/), let month = months[String(m.1)] { return make(Int(m.3)!, month, Int(m.2)!) }
        return nil
    }
}
