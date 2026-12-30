import SwiftUI

struct ItemDetailView: View {
    @State private var shoppingMessage = ""
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var updatingQuantity = false
    @State private var operationError: String?
    @State private var deleting = false
    @State private var showDeleteConfirmation = false

    @State private var facts: ScanResult?
    @State private var checking = false
    @State private var lookupMessage: String?
    @State private var buyingAgain = false
    @State private var isConsuming = false
    @State private var consumedLast = false
    private let initialItem: InventoryItem
    private var busy: Bool { isConsuming || updatingQuantity || deleting }

    init(item: InventoryItem) {
        initialItem = item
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
        .alert("Operazione non riuscita", isPresented: Binding(
            get: { operationError != nil }, set: { if !$0 { operationError = nil } }
        )) {
            Button("OK") { operationError = nil }
        } message: { Text(operationError ?? "") }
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

                VStack(spacing: 14) {
                    expiry(for: item)
                    Divider()
                    details(for: item)
                    Divider()
                    QuantityStepper(quantity: Binding(
                        get: { item.quantity },
                        set: { quantity in
                            guard !busy, quantity != item.quantity else { return }
                            updatingQuantity = true
                            Task {
                                await store.update(id: item.id, quantity: quantity)
                                operationError = store.error?.localizedDescription
                                updatingQuantity = false
                            }
                        }
                    ), range: 1...999)
                    .disabled(busy)
                    .overlay { if updatingQuantity { ProgressView() } }
                }
                .padding(18)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 22))

                VStack(spacing: 10) {
                    Button {
                        isConsuming = true
                        Task {
                            await store.decrementQuantity(for: item)
                            operationError = store.error?.localizedDescription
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
                    .disabled(busy)
                    buyAgainButton
                }

                if let code = item.barcode, ScanResult.validCode(code) {
                    catalogue(code)
                }

                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label("Elimina prodotto", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.statusExpired)
                        .frame(minHeight: 44)
                }
                .disabled(busy)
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
                deleting = true
                Task {
                    await store.delete(id: item.id)
                    operationError = store.error?.localizedDescription
                    deleting = false
                    if liveItem == nil { dismiss() }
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
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            CachedThumbnail(url: item.imageURL.flatMap(URL.init(string:)), side: 90, cornerRadius: 18,
                            contentMode: .fit, compartment: item.compartment, category: item.category)
                .frame(width: 94, height: 94)
                .background(.white, in: RoundedRectangle(cornerRadius: 19))
                .clipShape(RoundedRectangle(cornerRadius: 19))
            VStack(alignment: .leading, spacing: 5) {
                if let category = item.category {
                    Text(CategoryRegistry.displayName(for: category))
                        .font(.subheadline.weight(.medium)).opacity(0.88)
                }
                Text(item.name)
                    .font(.system(.title, design: .serif, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                if let brand = item.brand?.nilIfEmpty {
                    Text(brand).font(.subheadline).accessibilityLabel("Marca \(brand)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .pantryHero()
    }

    private func expiry(for item: InventoryItem) -> some View {
        let status = ItemStatus.from(statusString: item.status)
        let tint = item.expirationDate == nil ? Color.textSecondary : status.color
        return HStack(spacing: 12) {
            Image(systemName: item.expirationDate == nil ? "calendar" : status.symbol)
                .font(.title2)
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(tint.opacity(0.1), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(item.isEstimated ? "Scadenza stimata" : "Scadenza")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                Text(item.fullExpiryDate ?? "Non indicata")
                    .font(.headline).foregroundStyle(Color.textPrimary)
            }
            Spacer(minLength: 0)
            if let relative = item.expiryText(), !typeSize.isAccessibilitySize {
                if status == .expired {
                    StatusBadge(status: status)
                } else if status == .expiringSoon {
                    Text(relative).font(.footnote.bold()).foregroundStyle(tint)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(tint.opacity(0.1), in: Capsule())
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(status == .expired ? "Prodotto scaduto" : "")
    }

    private func catalogue(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let facts {
                VStack(alignment: .leading, spacing: 12) {
                    Text(facts.productName ?? code).font(.headline)
                    Text([code, facts.packageQuantity].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote.monospacedDigit())
                    ProductFacts(result: facts)
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.colorScheme, .dark)
                    .padding(16)
                    .pantryHero()
            } else {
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
                    HStack(spacing: 12) {
                        Image(systemName: "barcode.viewfinder").font(.title2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Consulta scheda prodotto").font(.subheadline.weight(.semibold))
                            Text(lookupMessage ?? code).font(.footnote.monospacedDigit()).foregroundStyle(Color.textSecondary)
                        }
                        Spacer()
                        if checking { ProgressView() }
                        else { Image(systemName: "chevron.right").font(.footnote.bold()) }
                    }
                    .padding(16)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 20))
                }
                .disabled(checking)
            }
        }
    }

    @ViewBuilder
    private func details(for item: InventoryItem) -> some View {
        let storage = item.storageCode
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
