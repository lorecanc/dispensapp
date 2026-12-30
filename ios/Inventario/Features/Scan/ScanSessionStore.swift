import SwiftUI

// Queue item state for the central scan session.
enum ScanItemState: String, Sendable {
    case pending
    case loading
    case found
    case notFound
    case error
}

/// Le scelte personali restano separate dalla scheda originale del catalogo.
struct ProductEdits: Sendable {
    let name: String
    let brand: String?
    let category: String?
    let storage: String?
}

struct ScanQueueItem: Identifiable, Sendable {
    let id: UUID
    let barcode: String
    var state: ScanItemState
    var result: ScanResult?
    var errorMessage: String?
    let createdAt: Date
    var quantity = 1
    var expiration: Date?
    var edits: ProductEdits?
    var name: String? { edits?.name ?? result?.productName }
    var brand: String? { if let edits { edits.brand } else { result?.brand } }
    var category: String? { if let edits { edits.category } else { result?.category } }
    var ready: Bool { state == .found && name?.nilIfEmpty != nil }

    func storage(in items: [InventoryItem]) -> String? {
        if let edits { return edits.storage }
        guard result?.provider == "local" else { return nil }
        return items.first(where: { $0.barcode == barcode })?.storageLocation
    }
}

@Observable
@MainActor
final class ScanSessionStore {
    var queue: [ScanQueueItem] = []

    let cooldown: TimeInterval = 1.5
    let maxQueueSize = 20

    // Single debounce source of truth: per-barcode last accepted time.
    private var lastSeen: [String: Date] = [:]

    private let client: APIClient
    private let fetcher: (@Sendable (String) async throws -> ScanResult)?

    init(
        client: APIClient = .shared,
        fetcher: (@Sendable (String) async throws -> ScanResult)? = nil
    ) {
        self.client = client
        self.fetcher = fetcher
    }

    // Debounced enqueue: nil/empty discarded, same barcode inside
    // cooldown skipped, different barcodes pass immediately.
    @discardableResult
    func enqueue(_ barcode: String?) -> UUID? {
        guard let code = barcode?.trimmingCharacters(in: .whitespacesAndNewlines),
              ScanResult.validCode(code), queue.count < maxQueueSize
        else { return nil }
        let now = Date()
        if let last = lastSeen[code], now.timeIntervalSince(last) < cooldown {
            return nil
        }
        guard !queue.contains(where: { $0.barcode == code }) else { return nil }
        lastSeen[code] = now
        let item = ScanQueueItem(
            id: UUID(),
            barcode: code,
            state: .pending,
            result: nil,
            errorMessage: nil,
            createdAt: now
        )
        queue.append(item)
        return item.id
    }

    // Main entry: enqueue then fetch off-main via APIClient (already Sendable).
    func enqueueAndFetch(_ barcode: String?) async {
        guard let id = enqueue(barcode) else { return }
        await fetch(id: id)
    }

    func fetch(id: UUID) async {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        queue[index].state = .loading
        queue[index].errorMessage = nil
        let barcode = queue[index].barcode
        do {
            let result: ScanResult
            if let fetcher {
                result = try await fetcher(barcode)
            } else {
                result = try await client.scan(barcode: barcode)
            }
            if result.found {
                updateState(id: id, to: .found, result: result)
            } else {
                updateState(id: id, to: .notFound, result: result)
            }
        } catch {
            if let apiError = error as? APIError, apiError == .notFound {
                updateState(id: id, to: .notFound, errorMessage: apiError.localizedDescription)
            } else {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                updateState(id: id, to: .error, errorMessage: message)
            }
        }
    }

    func updateState(id: UUID, to state: ScanItemState, result: ScanResult? = nil, errorMessage: String? = nil) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        queue[index].state = state
        queue[index].result = result
        queue[index].errorMessage = errorMessage
    }

    func edit(id: UUID, product: ScanResult, edits: ProductEdits, quantity: Int, expiration: Date?) {
        guard let index = queue.firstIndex(where: { $0.id == id && $0.barcode == product.barcode }),
              !edits.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        queue[index].edits = edits
        queue[index].quantity = quantity
        queue[index].expiration = expiration
        updateState(id: id, to: .found, result: product)
    }

    /// Conserva le correzioni sui prodotti rimasti in coda dopo un salvataggio parziale.
    func applyReview(_ reviewed: [ScanQueueItem]) {
        for item in reviewed {
            guard let index = queue.firstIndex(where: { $0.id == item.id }) else { continue }
            queue[index].quantity = item.quantity
            queue[index].expiration = item.expiration
        }
    }

    func clear() {
        queue.removeAll()
        lastSeen.removeAll()
    }

    func delete(id: UUID) {
        queue.removeAll(where: { $0.id == id })
    }

    func retry(id: UUID) async {
        guard queue.firstIndex(where: { $0.id == id }) != nil else { return }
        updateState(id: id, to: .pending)
        await fetch(id: id)
    }
}
