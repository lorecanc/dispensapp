import Foundation

enum ProductSource: String, Codable, Sendable, Hashable, CaseIterable {
    case food
    case beauty
    case petfood
    case product

    var displayName: String {
        switch self {
        case .food: return "Alimentare"
        case .beauty: return "Cosmetici"
        case .petfood: return "Pet food"
        case .product: return "Non alimentare"
        }
    }
}

struct ScanResult: Codable, Sendable {
    let barcode: String
    let name: String?
    let brand: String?
    let categories: [String]
    let imageURL: String?
    let found: Bool
    let message: String?
    /// Campo additivo (T11): categoria suggerita dal backend dagli tag OFF.
    /// Nil con backend non aggiornati. `var` + default: memberwise init
    /// invariato per i call site esistenti (mock di test inclusi).
    var suggestedCategory: String? = nil
    /// Campi additivi (gemelli OFF): sorgente/tipo prodotto dal backend v3.
    /// Nil con backend non aggiornati. `var` + default: memberwise init
    /// invariato per i call site esistenti.
    var source: String? = nil
    var productType: String? = nil
    /// Campo additivo: gruppo PNNS OFF (pnns_groups_1 slugificato) dal backend v3.
    /// Nil con backend non aggiornati. `var` + default: memberwise init
    /// invariato per i call site esistenti.
    var pnnsGroup: String? = nil

    var packageQuantity: String?
    var ingredients: String?
    var nutriscoreGrade: String?
    var novaGroup: Int?
    var provider: String?
    var fdcID: Int?

    static func validCode(_ code: String) -> Bool {
        (8...14).contains(code.count) && code.utf8.allSatisfy { (48...57).contains($0) }
    }

    var productName: String? { name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
    var category: String? {
        let keys = CategoryRegistry.validCategoryKeys
        if let suggestedCategory, keys.contains(suggestedCategory) { return suggestedCategory }
        guard sourceEnum == nil || sourceEnum == .food || sourceEnum == .product else { return nil }
        return categories.first(where: keys.contains)
    }

    var catalog: String {
        if provider == "local" { return "Dalla tua dispensa" }
        if provider == "usda" { return "USDA FoodData Central" }
        switch sourceEnum {
        case .beauty: return "Open Beauty Facts"
        case .petfood: return "Open Pet Food Facts"
        case .product: return "Open Products Facts"
        default: return "Open Food Facts"
        }
    }

    var catalogURL: URL? {
        guard found, provider != "local", Self.validCode(barcode) else { return nil }
        if provider == "usda" {
            return fdcID.flatMap { URL(string: "https://fdc.nal.usda.gov/food-details/\($0)/nutrients") }
        }
        let host = catalog.lowercased().replacingOccurrences(of: " ", with: "")
        return URL(string: "https://world.\(host).org/product/\(barcode)")
    }

    static func local(_ item: InventoryItem) -> ScanResult {
        ScanResult(barcode: item.barcode ?? "", name: item.name, brand: item.brand,
                   categories: [], imageURL: item.imageURL, found: true, message: nil,
                   suggestedCategory: item.category, source: item.source, productType: item.productType,
                   provider: "local")
    }

    /// Vista tipizzata e tollerante di `source`: valori sconosciuti -> nil,
    /// mai fatalError/force-unwrap, mai fallimento di Decodable.
    var sourceEnum: ProductSource? { (source ?? productType).flatMap(ProductSource.init) }

    enum CodingKeys: String, CodingKey {
        case barcode, name, brand, categories, found, message, source
        case ingredients, provider
        case packageQuantity = "package_quantity"
        case nutriscoreGrade = "nutriscore_grade"
        case novaGroup = "nova_group"
        case fdcID = "fdc_id"
        case imageURL = "image_url"
        case suggestedCategory = "suggested_category"
        case productType = "product_type"
        case pnnsGroup = "pnns_group"
    }

    /// True quando il prodotto manca o ha dati incompleti e vale la pena arricchirlo.
    var needsEnrichment: Bool {
        guard found else { return true }
        if name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true { return true }
        return imageURL == nil
    }
}
