import Foundation

struct InventoryItem: Codable, Identifiable, Equatable {
    let id: Int
    let barcode: String?
    let name: String
    let brand: String?
    let expirationDate: Date?
    let isEstimated: Bool
    let category: String?
    let imageURL: String?
    let createdAt: Date
    let quantity: Int
    let status: String
    /// Campo additivo (T11): scelta utente esplicita ("frigo"|"freezer"|"dispensa"),
    /// nil = derivata dalla categoria (backend persiste NULL). Decodifica tollerante
    /// su payload senza chiave; `var` + default: memberwise init invariato.
    var storageLocation: String? = nil
    /// Campi additivi (T8c): sorgente/tipo prodotto ("food"|"beauty"|"petfood"|"product"),
    /// nil = non impostato. Decodifica tollerante come sopra.
    var source: String? = nil
    var productType: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, barcode, name, brand, category, quantity, status, source
        case expirationDate = "expiration_date"
        case isEstimated = "is_estimated"
        case imageURL = "image_url"
        case createdAt = "created_at"
        case storageLocation = "storage_location"
        case productType = "product_type"
    }

    static func == (lhs: InventoryItem, rhs: InventoryItem) -> Bool {
        lhs.id == rhs.id
    }
}

extension InventoryItem {
    var storageCode: String {
        storageLocation ?? CategoryRegistry.storageLocation(for: category ?? "")
    }

    var compartment: Compartment {
        Compartment.inferCompartment(name: name, category: category)
    }

    func matches(_ query: String, compartment selected: Compartment?, storage: String?) -> Bool {
        if let selected, compartment != selected { return false }
        if let storage, storageCode != storage { return false }
        guard !query.isEmpty else { return true }
        return [name, brand, barcode, category, category.map(CategoryRegistry.displayName(for:))]
            .compactMap { $0 }
            .contains { $0.localizedStandardContains(query) }
    }

    /// L'API restituisce date senza ora. Il decoder usa mezzanotte UTC.
    private static let dateCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    var fullExpiryDate: String? {
        var format = Date.FormatStyle.dateTime.day().month(.wide).year().locale(Locale(identifier: "it_IT"))
        format.timeZone = .gmt
        return expirationDate?.formatted(format)
    }

    func expiryText(now: Date = .now, timeZone: TimeZone = .current) -> String? {
        guard let expirationDate else { return nil }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        let utc = Self.dateCalendar
        let today = local.dateComponents([.year, .month, .day], from: now)
        guard let start = utc.date(from: today),
              let days = utc.dateComponents([.day], from: start, to: expirationDate).day else { return fullExpiryDate }
        let text: String
        switch days {
        case -1: text = "Ieri"
        case 0: text = "Oggi"
        case 1: text = "Domani"
        case 2...6: text = "Tra \(days) giorni"
        default:
            var format = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(Locale(identifier: "it_IT"))
            format.timeZone = utc.timeZone
            text = expirationDate.formatted(utc.component(.year, from: expirationDate) == today.year ? format : format.year())
        }
        return isEstimated ? "≈ \(text)" : text
    }
}

extension Collection where Element == InventoryItem {
    /// Con un codice si sommano solo i lotti dello stesso prodotto. A mano il
    /// confronto è sul nome completo e sull'eventuale marca inserita.
    func stockCount(barcode: String?, name: String, brand: String) -> Int {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let maker = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard barcode?.nilIfEmpty != nil || !title.isEmpty else { return 0 }
        return reduce(0) { count, item in
            if let code = barcode?.nilIfEmpty {
                return item.barcode == code ? count + item.quantity : count
            }
            guard item.name.localizedCaseInsensitiveCompare(title) == .orderedSame,
                  maker.isEmpty || item.brand?.localizedCaseInsensitiveCompare(maker) == .orderedSame else { return count }
            return count + item.quantity
        }
    }
}

extension JSONDecoder.DateDecodingStrategy {
    // Shared formatters (configured once, never mutated afterwards) to avoid
    // allocating a formatter per decoded date field. Both formatter types are
    // documented as thread-safe once configured; ISO8601DateFormatter lacks a
    // Sendable annotation in the SDK, hence nonisolated(unsafe). The two ISO
    // variants are separate instances because mutating shared formatOptions
    // concurrently would race.
    private nonisolated(unsafe) static let iso8601Fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private nonisolated(unsafe) static let iso8601InternetDateTime: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let isoNoTzNoFractionFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    private static let isoNoTzFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    private static let ymdFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    static var inventoryDate: JSONDecoder.DateDecodingStrategy {
        .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)

            if let date = iso8601Fractional.date(from: dateString) {
                return date
            }

            if let date = iso8601InternetDateTime.date(from: dateString) {
                return date
            }

            // Handle naive timestamps without fractional seconds (e.g. "2026-09-06T10:02:00");
            // the GMT-configured formatter interprets them as UTC.
            if let date = isoNoTzNoFractionFormatter.date(from: dateString) {
                return date
            }

            // Handle ISO timestamps without timezone suffix (e.g. "2026-06-24T15:56:43.156523")
            if let date = isoNoTzFormatter.date(from: dateString) {
                return date
            }

            if let date = ymdFormatter.date(from: dateString) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Cannot decode date: \(dateString)"
            )
        }
    }
}
