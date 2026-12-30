import SwiftUI

struct ShoppingListView: View {
    @State private var shoppingMessage = ""
    @Environment(InventoryStore.self) private var pantryStore
    @Environment(ShoppingStore.self) private var store
    @State private var query = ""
    @State private var scope: ShoppingScope = .all
    @State private var showEntry = false
    @State private var showMarkdownSheet = false
    @State private var showCreateListSheet = false
    @State private var showManageListsSheet = false
    @State private var showDeleteConfirm = false
    @State private var pendingDeleteList: ShoppingList?
    @State private var newListName = ""
    @State private var showShoppingScanner = false
    @State private var expandedCompartments: Set<String> = Set(Compartment.supermarketOrder.map(\.rawValue))

    private func groupedItems(_ items: [ShoppingListItem]) -> [(Compartment, [ShoppingListItem])] {
        let grouped = Dictionary(grouping: items) { item in
            Compartment.resolved(for: item)
        }
        return Compartment.supermarketOrder.compactMap { comp in
            guard let arr = grouped[comp], !arr.isEmpty else { return nil }
            return (comp, arr)
        }
    }

    private func binding(for comp: Compartment) -> Binding<Bool> {
        Binding(
            get: { expandedCompartments.contains(comp.rawValue) },
            set: { expanded in
                if expanded { expandedCompartments.insert(comp.rawValue) }
                else { expandedCompartments.remove(comp.rawValue) }
            }
        )
    }

    var body: some View {
        ZStack {
            Color.pantryCream.ignoresSafeArea()

            List {
                if store.lists.isEmpty {
                    if store.isLoading {
                        ProgressView("Caricamento liste…")
                            .frame(maxWidth: .infinity, minHeight: 180)
                            .pantryListInset()
                    } else {
                        EmptyStateView(
                            artwork: .basket,
                            title: "Lista della spesa",
                            message: "Crea la prima lista e spunta i prodotti mentre fai la spesa."
                        ) {
                            Button { showCreateListSheet = true } label: {
                                Label("Crea lista", systemImage: "plus")
                            }
                            .buttonStyle(PantryActionStyle())
                        }
                        .pantryListInset()
                    }
                } else if let list = store.selectedList {
                    listContent(list)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.pantryCream)
            .listSectionSpacing(12)
        }
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Cerca prodotto o reparto")
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: store.selectedList?.id) {
            scope = .all
            query = ""
            expandedCompartments = Set(Compartment.supermarketOrder.map(\.rawValue))
        }
        .refreshable {
            await store.fetchLists(pantryId: pantryStore.selectedPantryId)
        }
        .overlay(alignment: .top) {
            if let error = store.error, !showEntry {
                BannerView(message: error.localizedDescription, style: .error, autoDismiss: true) {
                    store.error = nil
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                listManagementMenu
            }
            if store.selectedList != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showShoppingScanner = true } label: {
                        Label("Scansiona codice a barre", systemImage: "barcode.viewfinder")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task {
                            await store.exportMarkdown(pantryId: pantryStore.selectedPantryId)
                            showMarkdownSheet = true
                        }
                    } label: {
                        Label("Esporta markdown", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showCreateListSheet = true
                    } label: {
                        Label("Nuova lista", systemImage: "plus")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .tint(Color.pantryMoss)
                .accessibilityLabel("Altre azioni spesa")
            }
        }
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .task {
            await store.fetchLists(pantryId: pantryStore.selectedPantryId)
        }
        .shoppingConfirmation($shoppingMessage)
        .sheet(isPresented: $showMarkdownSheet) {
            markdownSheet
        }
        .sheet(isPresented: $showManageListsSheet) {
            manageListsSheet
        }
        .sheet(isPresented: $showCreateListSheet) {
            createListSheet
        }
        .sheet(isPresented: $showEntry) {
            ShoppingEntrySheet(name: query) { message in
                shoppingMessage = message
                query = ""
                if scope == .done { scope = .all }
            }
        }
        .sheet(isPresented: $showShoppingScanner) {
            ScannerViewWrapper(forShopping: true)
        }
    }

    @ViewBuilder
    private func listContent(_ list: ShoppingList) -> some View {
        let matches = list.matching(query)
        let visible = matches.filter(scope.includes)
        Section {
            VStack(spacing: 10) {
                if query.isEmpty {
                    shoppingHeader(list)
                }
                if !list.items.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(ShoppingScope.allCases, id: \.self) { option in
                                ListScopeButton(title: option.rawValue, count: matches.filter(option.includes).count,
                                                selected: option == scope) {
                                    scope = option
                                }
                            }
                        }
                    }
                    .sensoryFeedback(.selection, trigger: scope)
                }
            }
            .pantryListInset()
        }
        if visible.isEmpty {
            emptyResults(list)
                .pantryListInset()
        } else {
            ForEach(groupedItems(visible), id: \.0.rawValue) { compartment, items in
                Section {
                    PantryDisclosureGroup(
                        title: compartment.label, icon: compartment.icon, count: items.count,
                        tone: .neutral, isExpanded: binding(for: compartment)
                    ) {
                        ForEach(items) { item in
                            shoppingRow(item: item)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                .listRowBackground(Color.surface)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        Task { await store.deleteItem(pantryId: pantryStore.selectedPantryId, itemId: item.id) }
                                    } label: {
                                        Label("Elimina", systemImage: "trash")
                                    }
                                    .tint(Color.statusExpired)
                                }
                        }
                    }
                }
            }
        }
    }

    private func emptyResults(_ list: ShoppingList) -> some View {
        let finished = !list.items.isEmpty && scope == .remaining && query.isEmpty
        return VStack(spacing: 10) {
            Image(systemName: finished ? "checkmark.seal.fill" : query.isEmpty ? "basket" : "magnifyingglass")
                .font(.largeTitle)
                .foregroundStyle(Color.pantryMoss)
            Text(finished ? "Hai preso tutto!" : !query.isEmpty ? "Nessun risultato" :
                    list.items.isEmpty ? "Aggiungi il primo prodotto" : "Ancora nessun acquisto")
                .font(.system(.title3, design: .serif, weight: .bold))
                .foregroundStyle(Color.textPrimary)
            if let name = query.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty {
                Button {
                    showEntry = true
                } label: {
                    Label("Aggiungi “\(name)”", systemImage: "plus").lineLimit(2)
                }
                .buttonStyle(PantryActionStyle())
            }
            if scope != .all || !query.isEmpty {
                Button("Mostra tutti") {
                    scope = .all
                    query = ""
                }
                .buttonStyle(PantryActionStyle(secondary: true))
            }
        }
        .multilineTextAlignment(.center)
        .padding(18)
        .frame(maxWidth: .infinity)
    }

    private func shoppingHeader(_ list: ShoppingList) -> some View {
        let total = list.items.count
        let checked = list.items.filter(\.checked).count
        return PantryHeader(
            artwork: .basket,
            title: "Spesa",
            summary: total == 0 ? "Lista vuota" : checked == total ? "Spesa completata" : "\(checked) su \(total) nel carrello",
            progress: total == 0 ? nil : Double(checked) / Double(total)
        ) { showEntry = true }
    }

    // Gestione liste: Picker nel Menu leading + sheet di gestione (tap nome).
    private var listManagementMenu: some View {
        @Bindable var storeBindable = store
        return Menu {
            Picker("Lista", selection: $storeBindable.selectedListId) {
                ForEach(store.lists) { list in
                    Text(list.name).tag(Optional(list.id))
                }
            }
            Divider()
            Button {
                showManageListsSheet = true
            } label: {
                Label("Gestisci liste", systemImage: "list.bullet")
            }
            Button {
                showCreateListSheet = true
            } label: {
                Label("Nuova lista", systemImage: "plus")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "list.bullet")
                Text(store.selectedList?.name ?? "Spesa")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.pantryMoss)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.pantryMoss)
            }
            .contentShape(Rectangle())
        }
        .tint(Color.pantryMoss)
        .accessibilityLabel("Gestisci liste della spesa")
        .accessibilityHint("Cambia lista attiva o gestisci le liste")
        .accessibilityValue(store.selectedList?.name ?? "Spesa")
    }

    // MARK: - Row

    private func shoppingRow(item: ShoppingListItem) -> some View {
        Button {
            Task { await store.toggleChecked(pantryId: pantryStore.selectedPantryId, item: item) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.checked ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.checked ? Color.pantryMoss : Color.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
                Text(item.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(item.checked ? Color.textSecondary : Color.textPrimary)
                    .strikethrough(item.checked)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                QuantityBadge(quantity: item.quantity)
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                Task { await store.toggleChecked(pantryId: pantryStore.selectedPantryId, item: item) }
            } label: {
                Label(item.checked ? "Segna da acquistare" : "Segna completato", systemImage: item.checked ? "square" : "checkmark.square")
            }
            .accessibilityLabel(item.checked ? "Segna da acquistare \(item.name)" : "Segna completato \(item.name)")
            Button(role: .destructive) {
                Task { await store.deleteItem(pantryId: pantryStore.selectedPantryId, itemId: item.id) }
            } label: {
                Label("Elimina", systemImage: "trash")
            }
            .accessibilityLabel("Elimina \(item.name)")
        }
        .disabled(store.toggling.contains(item.id))
        .sensoryFeedback(.selection, trigger: item.checked)
        .accessibilityLabel(item.name)
        .accessibilityValue(item.checked ? "Completato, quantità \(item.quantity)" : "Da acquistare, quantità \(item.quantity)")
        .accessibilityHint("Tocca per cambiare stato, scorri per eliminare")
        .dynamicTypeSize(.xSmall ... .accessibility2)
    }

    // MARK: - Sheets

    private var markdownSheet: some View {
        NavigationStack {
            ScrollView {
                if let md = store.exportedMarkdown {
                    Text(md)
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                } else {
                    ProgressView()
                        .padding()
                }
            }
            .background(Color.pantryCream)
            .pantryForm()
            .navigationTitle("Markdown Spesa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { showMarkdownSheet = false }
                }
                if let md = store.exportedMarkdown {
                    ToolbarItem(placement: .confirmationAction) {
                        ShareLink(item: md, preview: SharePreview("Lista Spesa")) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .tint(Color.pantryMoss)
                    }
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
    }

    private var manageListsSheet: some View {
        NavigationStack {
            List {
                Section("Liste") {
                    ForEach(store.lists) { list in
                        HStack {
                            Button {
                                store.selectedListId = list.id
                            } label: {
                                HStack {
                                    Text(list.name)
                                        .foregroundStyle(Color.textPrimary)
                                    Spacer()
                                    if store.selectedListId == list.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.pantryMoss)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Seleziona lista \(list.name)")
                            Button(role: .destructive) {
                                pendingDeleteList = list
                                showDeleteConfirm = true
                            } label: {
                                Image(systemName: "trash")
                            }
                            .tint(Color.statusExpired)
                            .accessibilityLabel("Elimina lista \(list.name)")
                        }
                    }
                }
            }
            .pantryForm()
            .navigationTitle("Gestisci liste")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { showManageListsSheet = false }
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .confirmationDialog(
                "Elimina lista?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Elimina", role: .destructive) {
                    if let list = pendingDeleteList {
                        Task {
                            await store.deleteShoppingList(pantryId: pantryStore.selectedPantryId, id: list.id)
                        }
                        pendingDeleteList = nil
                    }
                }
                Button("Annulla", role: .cancel) { pendingDeleteList = nil }
            } message: {
                Text("La lista verrà eliminata definitivamente.")
            }
        }
    }

    private var createListSheet: some View {
        NavigationStack {
            Form {
                Section("Nome lista") {
                    TextField("Es. Spesa settimanale", text: $newListName)
                        .autocorrectionDisabled()
                }
            }
            .pantryForm()
            .navigationTitle("Nuova lista")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") {
                        showCreateListSheet = false
                        newListName = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crea") {
                        Task {
                            let name = newListName.trimmingCharacters(in: .whitespaces)
                            await store.createList(pantryId: pantryStore.selectedPantryId, name: name.isEmpty ? "Spesa" : name)
                            showCreateListSheet = false
                            newListName = ""
                        }
                    }
                    .tint(Color.pantryMoss)
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
    }
}
