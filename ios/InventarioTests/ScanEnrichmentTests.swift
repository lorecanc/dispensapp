import XCTest
@testable import Inventario

/// Logica di arricchimento OFF: quando mostrare la CTA "Arricchisci su
/// Open Food Facts" (ScanPreviewSheet usa `result.needsEnrichment`).
final class ScanEnrichmentTests: XCTestCase {

    private func result(found: Bool, name: String? = nil, imageURL: String? = nil) -> ScanResult {
        ScanResult(
            barcode: "8076809514381",
            name: name,
            brand: "Barilla",
            categories: ["pasta"],
            imageURL: imageURL,
            found: found,
            message: nil
        )
    }

    func testNotFoundNeedsEnrichment() {
        XCTAssertTrue(result(found: false).needsEnrichment)
    }

    func testFoundWithEmptyNameNeedsEnrichment() {
        XCTAssertTrue(result(found: true, name: "", imageURL: "https://example.com/pic.jpg").needsEnrichment)
    }

    func testFoundWithBlankNameNeedsEnrichment() {
        XCTAssertTrue(result(found: true, name: "   ", imageURL: "https://example.com/pic.jpg").needsEnrichment)
    }

    func testFoundWithNameButNoImageNeedsEnrichment() {
        XCTAssertTrue(result(found: true, name: "Spaghetti", imageURL: nil).needsEnrichment)
    }

    func testFoundCompleteDoesNotNeedEnrichment() {
        XCTAssertFalse(
            result(found: true, name: "Spaghetti", imageURL: "https://example.com/pic.jpg").needsEnrichment
        )
    }
}

extension ScanEnrichmentTests {
    func testLocalizedMetadataAndSource() throws {
        let data = Data(#"{"barcode":"3017620422003","found":true,"categories":["unknown","pasta"],"product_type":"food","package_quantity":"500 g","ingredients":"Grano","nutriscore_grade":"B","nova_group":1}"#.utf8)
        let product = try JSONDecoder().decode(ScanResult.self, from: data)
        XCTAssertEqual(product.packageQuantity, "500 g")
        XCTAssertEqual(product.ingredients, "Grano")
        XCTAssertEqual(product.nutriscoreGrade, "B")
        XCTAssertEqual(product.novaGroup, 1)
        XCTAssertEqual(product.category, "pasta")
        XCTAssertEqual(product.catalogURL?.host, "world.openfoodfacts.org")
    }

    @MainActor
    func testQueueNeverEvictsAnUnsavedItem() throws {
        let session = ScanSessionStore()
        XCTAssertNil(session.enqueue("1234567"))
        XCTAssertNil(session.enqueue("1234abcd"))
        let id = try XCTUnwrap(session.enqueue("8076809514381"))
        session.updateState(id: id, to: .found, result: result(found: true, name: "  "))
        XCTAssertFalse(session.queue[0].ready)
        session.updateState(id: id, to: .found, result: result(found: true, name: "Pasta"))
        XCTAssertTrue(session.queue[0].ready)
        XCTAssertNil(session.enqueue("8076809514381"))
        for index in 1..<session.maxQueueSize {
            XCTAssertNotNil(session.enqueue(String(10000000 + index)))
        }
        XCTAssertNil(session.enqueue("98888888"))
        XCTAssertEqual(session.queue.first?.id, id)
        session.delete(id: id)
        XCTAssertNotNil(session.enqueue("98888888"))
        XCTAssertEqual(session.queue.count, session.maxQueueSize)
    }

    @MainActor
    func testDeletingWhileLoadingDoesNotReinsert() throws {
        let session = ScanSessionStore()
        let id = try XCTUnwrap(session.enqueue("8076809514381"))
        session.updateState(id: id, to: .loading)
        session.delete(id: id)
        session.updateState(id: id, to: .found, result: result(found: true, name: "Pasta"))
        XCTAssertTrue(session.queue.isEmpty)
    }
}

extension ScanEnrichmentTests {
    @MainActor
    func testReviewedValuesStayWithTheirOriginalProduct() throws {
        let session = ScanSessionStore()
        let first = try XCTUnwrap(session.enqueue("8076809514381"))
        let second = try XCTUnwrap(session.enqueue("3017620422003"))
        var reviewed = session.queue
        let date = Date()
        reviewed[1].quantity = 4
        reviewed[1].expiration = date
        session.delete(id: first)
        session.applyReview(reviewed)
        XCTAssertEqual(session.queue.map(\.id), [second])
        XCTAssertEqual(session.queue.first?.quantity, 4)
        XCTAssertEqual(session.queue.first?.expiration, date)
    }
}

extension ScanEnrichmentTests {
    @MainActor
    func testCompletedUnknownCodeIsReadyWithoutChangingCatalog() throws {
        let session = ScanSessionStore()
        let raw = result(found: false)
        let id = try XCTUnwrap(session.enqueue(raw.barcode))
        session.updateState(id: id, to: .notFound, result: raw)
        let edits = ProductEdits(name: "Fusilli", brand: nil, category: "pasta", storage: "frigo")
        let expiry = Date()
        session.edit(id: id, product: raw, edits: edits, quantity: 3, expiration: expiry)
        let item = try XCTUnwrap(session.queue.first)
        XCTAssertTrue(item.ready)
        XCTAssertEqual(item.name, "Fusilli")
        XCTAssertNil(item.brand)
        XCTAssertEqual(item.storage(in: []), "frigo")
        XCTAssertEqual(item.category, "pasta")
        XCTAssertEqual(item.expiration, expiry)
        XCTAssertEqual(item.quantity, 3)
        XCTAssertEqual(item.result?.found, false)
        XCTAssertEqual(item.result?.brand, "Barilla")
    }

    @MainActor
    func testReviewCannotRecreateDiscardedItem() throws {
        let session = ScanSessionStore()
        let raw = result(found: true, name: "Riso")
        let id = try XCTUnwrap(session.enqueue(raw.barcode))
        session.delete(id: id)
        session.edit(id: id, product: raw, edits: ProductEdits(name: "Altro", brand: nil, category: nil, storage: nil),
                     quantity: 1, expiration: nil)
        XCTAssertTrue(session.queue.isEmpty)
    }

    func testStockCountsLotsWithoutConfusingSimilarNamesAndCodes() {
        let stock = ["12345678", "12345678", "12345679"].enumerated().map { index, code in
            InventoryItem(id: index, barcode: code, name: "Latte", brand: index == 2 ? "Alfa" : "Beta",
                          expirationDate: nil, isEstimated: false, category: "fresh-milk", imageURL: nil,
                          createdAt: .now, quantity: index + 1, status: "ok")
        }
        XCTAssertEqual(stock.stockCount(barcode: "12345678", name: "Latte", brand: ""), 3)
        XCTAssertEqual(stock.stockCount(barcode: "12345677", name: "Latte", brand: ""), 0)
        XCTAssertEqual(stock.stockCount(barcode: nil, name: " latte ", brand: ""), 6)
        XCTAssertEqual(stock.stockCount(barcode: nil, name: "Latte", brand: "alfa"), 3)
        XCTAssertEqual(stock.stockCount(barcode: nil, name: "Latt", brand: ""), 0)
    }
}
