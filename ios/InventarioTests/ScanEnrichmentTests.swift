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
