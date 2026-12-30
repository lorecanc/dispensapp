import SwiftUI

/// Stesso percorso per la spesa diretta e per il riacquisto dalla dispensa.
struct ShoppingEntrySheet: View {
    @Environment(InventoryStore.self) private var pantry
    @Environment(ShoppingStore.self) private var shopping
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool
    @State private var name: String
    @State private var category: String
    @State private var quantity = 1
    @State private var destination: Int?
    @State private var loading = true
    @State private var loadFailed = false
    @State private var saving = false
    @State private var lastAdded = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    private let onAdded: (String) -> Void

    init(name: String, category: String = "", quantity: Int = 1, onAdded: @escaping (String) -> Void) {
        _quantity = State(initialValue: quantity)
        _name = State(initialValue: name)
        _category = State(initialValue: category)
        self.onAdded = onAdded
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var list: ShoppingList? {
        shopping.lists.first { $0.id == destination }
    }

    private var existing: Int { list?.pendingQuantity(for: trimmed) ?? 0 }

    var body: some View {
        NavigationStack {
            Form {
                if loading {
                    ProgressView("Caricamento liste…")
                } else if loadFailed {
                    Section {
                        Text(shopping.error?.localizedDescription ?? "Impossibile caricare le liste.")
                        Button("Riprova") { Task { await loadLists() } }
                    }
                } else {
                    if !lastAdded.isEmpty {
                        Label(lastAdded, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.statusFresh)
                            .font(.subheadline.weight(.medium))
                            .pantryListInset()
                    }
                    Section {
                        if shopping.lists.isEmpty {
                            Label("Verrà creata la lista “Spesa”", systemImage: "cart.badge.plus")
                        } else {
                            Picker(selection: $destination) {
                                ForEach(shopping.lists) { list in
                                    Text(list.name).tag(Optional(list.id))
                                }
                            } label: {
                                Label("Lista", systemImage: "cart")
                                    .foregroundStyle(Color.pantryMoss)
                            }
                        }
                    }

                    Section {
                        HStack(spacing: 12) {
                            if !typing && !trimmed.isEmpty {
                                CachedThumbnail(url: nil, side: 46,
                                                compartment: Compartment.inferCompartment(name: name, category: category),
                                                category: category)
                            }
                            TextField("Nome del prodotto", text: $name)
                                .font(.headline)
                                .foregroundStyle(Color.textPrimary)
                                .focused($typing)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.words)
                                .submitLabel(.done)
                                .onSubmit { typing = false }
                                .frame(minHeight: 44)
                        }
                        if typing {
                            ForEach(shopping.suggestions.prefix(4)) { suggestion in
                                Button {
                                    name = suggestion.name
                                    category = suggestion.category ?? ""
                                    typing = false
                                } label: {
                                    Label(suggestion.name, systemImage: "arrow.up.left")
                                        .font(.subheadline)
                                }
                            }
                        }
                        CategoryPicker(selection: $category)
                        QuantityStepper(quantity: $quantity)
                    } footer: {
                        if existing > 0 {
                            Label("Già in lista ×\(existing). Verrà aggiunta una nuova riga.", systemImage: "info.circle")
                                .foregroundStyle(Color.statusSoon)
                        }
                    }
                    if let error = shopping.error {
                        Text(error.localizedDescription)
                            .foregroundStyle(Color.statusExpired)
                            .font(.callout)
                    }
                }
            }
            .pantryForm()
            .disabled(saving)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                if !loading && !loadFailed {
                    actions
                }
            }
            .navigationTitle("Aggiungi alla spesa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lastAdded.isEmpty ? "Annulla" : "Fine") { dismiss() }
                        .disabled(saving)
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(540), .large])
        .presentationDragIndicator(.visible)
        .task { await loadLists() }
        .task(id: trimmed) {
            shopping.suggestions = []
            guard trimmed.count >= 2, typing else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await shopping.fetchSuggestions(q: trimmed)
        }
    }

    private var actions: some View {
        VStack(spacing: 4) {
            Button { Task { await save(another: false) } } label: {
                if saving {
                    ProgressView().tint(Color.pantryLinen)
                } else {
                    Label(existing > 0 ? "Aggiungi comunque" : "Aggiungi alla lista", systemImage: "cart.badge.plus")
                }
            }
            .buttonStyle(PantryActionStyle())
            Button("Aggiungi e continua") { Task { await save(another: true) } }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .disabled(saving || trimmed.isEmpty || (list == nil && !shopping.lists.isEmpty))
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .background(Color.appBackground)
    }

    private func loadLists() async {
        loading = true
        if shopping.lists.isEmpty {
            await shopping.fetchLists(pantryId: pantry.selectedPantryId)
        } else {
            shopping.error = nil
        }
        guard !Task.isCancelled else { return }
        loadFailed = shopping.error != nil
        destination = shopping.selectedList?.id
        loading = false
        if !loadFailed && name.isEmpty { typing = true }
    }

    private func save(another: Bool) async {
        guard !saving, !trimmed.isEmpty, !loadFailed, !loading else { return }
        saving = true
        defer { saving = false }
        let product = trimmed
        let pantryID = pantry.selectedPantryId
        shopping.selectedListId = destination
        let department = category.isEmpty ? nil : Compartment.inferCompartment(name: product, category: category).rawValue
        await shopping.addItem(pantryId: pantryID, name: product, quantity: quantity, compartment: department)
        guard pantryID == pantry.selectedPantryId else { return }
        destination = shopping.selectedList?.id
        guard shopping.error == nil else { typing = false; return }
        let listName = shopping.selectedList?.name ?? "Spesa"
        onAdded(another ? "" : "Aggiunto a \(listName)")
        if another {
            lastAdded = "\(product) aggiunto a \(listName)"
            name = ""
            category = ""
            quantity = 1
            typing = true
        } else {
            dismiss()
        }
    }
}

extension View {
    func shoppingConfirmation(_ message: Binding<String>) -> some View {
        overlay(alignment: .bottom) {
            if !message.wrappedValue.isEmpty {
                Label(message.wrappedValue, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .foregroundStyle(Color.surface)
                    .background(Color.pantryMoss, in: Capsule())
                    .padding()
                    .allowsHitTesting(false)
                    .task(id: message.wrappedValue) {
                        AccessibilityNotification.Announcement(message.wrappedValue).post()
                        try? await Task.sleep(for: .seconds(2))
                        guard !Task.isCancelled else { return }
                        message.wrappedValue = ""
                    }
            }
        }
        .sensoryFeedback(.success, trigger: message.wrappedValue) { _, value in !value.isEmpty }
    }
}
