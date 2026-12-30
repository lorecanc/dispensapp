import SwiftUI

struct ItemDetailView: View {
    @State private var shoppingMessage = ""
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editQuantity: Int
    @State private var showDeleteConfirmation = false

    @State private var facts: ScanResult?
    @State private var checking = false
    @State private var lookupMessage: String?
    @State private var buyingAgain = false
    @State private var isConsuming = false
    @State private var consumedLast = false
    private let initialItem: InventoryItem

    init(item: InventoryItem) {
        initialItem = item
        _editQuantity = State(initialValue: item.quantity)
    }

    /// Item live dallo store, risolto a ogni render: i mutamenti di consume/
    /// update/delete si riflettono subito. Nil se l'item sparisce mentre il
    /// dettaglio è aperto (consumato a zero, eliminato, cambio dispensa).
    @MainActor
    private var liveItem: InventoryItem? {
        store.items.first { $0.id == initialItem.id }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let item = liveItem {
                    productView(item)
                } else if consumedLast {
                    ContentUnavailableView {
                        Label("Prodotto terminato", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.pantryMoss)
                    } description: {
                        Text("Hai consumato l’ultima unità di \(initialItem.name).")
                    } actions: {
                        buyAgainButton
                    }
                } else {
                    ContentUnavailableView(
                        "Prodotto non più in dispensa",
                        systemImage: "basket",
                        description: Text("Il prodotto è stato eliminato o consumato del tutto.")
                    )
                }
            }
            .background(Color.appBackground)
            .navigationTitle("Dettaglio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .shoppingConfirmation($shoppingMessage)
        .sheet(isPresented: $buyingAgain) {
            let item = liveItem ?? initialItem
            ShoppingEntrySheet(name: item.name, category: item.category ?? "") { shoppingMessage = $0 }
        }
        .sensoryFeedback(.success, trigger: consumedLast)
    }

    private func productView(_ item: InventoryItem) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                identity(for: item)

                if let code = item.barcode, ScanResult.validCode(code) {
                    if let facts {
                        ProductBanner(result: facts, name: facts.productName ?? item.name,
                                      category: facts.category ?? item.category ?? "")
                    } else {
                        VStack(spacing: 6) {
                            Button {
                                checking = true
                                lookupMessage = nil
                                Task {
                                    defer { checking = false }
                                    do {
                                        let product = try await store.client.productDetails(barcode: code)
                                        if product.found { facts = product }
                                        else { lookupMessage = "Nessuna scheda per questo codice." }
                                    } catch {
                                        lookupMessage = "Catalogo non disponibile. Riprova tra poco."
                                    }
                                }
                            } label: {
                                if checking { ProgressView() }
                                else { Label("Consulta scheda prodotto", systemImage: "barcode.viewfinder") }
                            }
                            .buttonStyle(PantryActionStyle(secondary: true))
                            .disabled(checking)
                            Text(lookupMessage ?? code).font(.footnote).foregroundStyle(Color.textSecondary)
                        }
                    }
                }

                VStack(spacing: 14) {
                    details(for: item)
                    Divider()
                    QuantityStepper(quantity: $editQuantity)
                        .onChange(of: editQuantity) { _, newValue in
                            // Solo le modifiche vere: il guard spezza il
                            // loop quando è un sync esterno (consume) a
                            // muovere lo stepper.
                            guard newValue != item.quantity else { return }
                            Task {
                                await store.update(id: item.id, quantity: newValue)
                            }
                        }
                        .onChange(of: item.quantity) { _, newValue in
                            editQuantity = newValue
                        }
                }
                .padding(18)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 22))

                VStack(spacing: 10) {
                    Button {
                        isConsuming = true
                        Task {
                            await store.decrementQuantity(for: item)
                            consumedLast = liveItem == nil && store.archivedIDs.contains(item.id)
                            isConsuming = false
                        }
                    } label: {
                        if isConsuming {
                            ProgressView().tint(Color.pantryLinen)
                        } else {
                            Label("Consuma un’unità", systemImage: "fork.knife")
                        }
                    }
                    .buttonStyle(PantryActionStyle())
                    .disabled(isConsuming)
                    buyAgainButton
                }

                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label("Elimina prodotto", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.statusExpired)
                        .frame(minHeight: 44)
                }
                .accessibilityLabel("Elimina \(item.name)")
            }
            .frame(maxWidth: 560)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog(
            "Eliminare \(item.name)?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Elimina", role: .destructive) {
                Task {
                    await store.delete(id: item.id)
                }
            }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Questa azione non può essere annullata.")
        }
    }

    private var buyAgainButton: some View {
        Button { buyingAgain = true } label: {
            Label("Aggiungi alla spesa", systemImage: "cart.badge.plus")
        }
        .buttonStyle(PantryActionStyle(secondary: true))
    }

    private func identity(for item: InventoryItem) -> some View {
        VStack(spacing: 8) {
            CachedThumbnail(
                url: item.imageURL.flatMap(URL.init(string:)),
                side: item.imageURL == nil ? 90 : 172, cornerRadius: 24,
                contentMode: .fit,
                compartment: item.compartment, category: item.category
            )
            .frame(width: item.imageURL == nil ? 90 : nil, height: item.imageURL == nil ? 90 : 172)
            .padding(.bottom, 6)

            Text(item.name)
                .font(.system(.title, design: .serif, weight: .bold))
                .foregroundStyle(Color.textPrimary)
            if let brand = item.brand, !brand.isEmpty {
                Text(brand)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityLabel("Marca \(brand)")
            }
            StatusBadge(status: ItemStatus.from(statusString: item.status))
        }
        .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private func details(for item: InventoryItem) -> some View {
        let storage = item.storageCode
        let date = item.fullExpiryDate
        detail(item.isEstimated ? "Scadenza stimata" : "Scadenza", value: date ?? "Non indicata", icon: "calendar")
        if let category = item.category, !category.isEmpty {
            detail("Categoria", value: CategoryRegistry.displayName(for: category), icon: "tag")
        }
        detail("Conservazione", value: CategoryRegistry.storageLabel(for: storage),
               icon: CategoryRegistry.storageIcon(for: storage) ?? "cabinet")
        if let source = (item.source ?? item.productType).flatMap(ProductSource.init) {
            detail("Tipo", value: source.displayName, icon: "shippingbox")
        }
    }

    private func detail(_ title: String, value: String, icon: String) -> some View {
        LabeledContent {
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(Color.textPrimary)
        } label: {
            Label(title, systemImage: icon)
                .foregroundStyle(Color.textSecondary)
        }
        .font(.subheadline)
    }
}
