import SwiftUI

struct InventoryListView: View {
    @State private var shoppingMessage = ""
    @Environment(InventoryStore.self) private var store
    @State private var searchText = ""
    @State private var selectedCompartment: Compartment? = nil
    @State private var showSettings = false
    @State private var showDetailItem: InventoryItem?
    @State private var showScanner = false
    @State private var showManagePantries = false
    @State private var showCreatePantry = false
    @State private var newPantryName = ""
    @State private var isCreatingPantry = false
    @State private var showInviteMembers = false
    @State private var showDeletePantryConfirm = false
    @State private var pendingDeletePantry: Pantry?
    @State private var showManageDeleteConfirm = false
    @State private var showHistorySheet = false
    @State private var selectedStatus: ItemStatus?
    @State private var selectedStorage: String?
    @State private var shoppingItem: InventoryItem?
    @AppStorage("groupInventoryByCompartment") private var groupByCompartment = false
    @State private var showManual = false
    @State private var showJoinPantry = false
    @State private var expandedCompartments: Set<String> = Set(ItemStatus.allCases.flatMap { status in Compartment.supermarketOrder.map { "\(status.rawValue)#\($0.rawValue)" } })
    @State private var pantrySuggestions: [Suggestion] = []
    @State private var manualPrefillBarcode = ""
    @State private var manualPrefillName = ""
    @State private var manualPrefillCategory = ""

    // MARK: - Filtering

    // T8: cached result, recomputed only when a relevant input changes (see
    // FilterKey), not on every body evaluation.
    @State private var cachedSections: [(ItemStatus, [InventoryItem])]?

    private var groupedItems: [(ItemStatus, [InventoryItem])] {
        cachedSections ?? Self.sections(
            items: store.items,
            archivedIDs: store.archivedIDs,
            searchText: searchText,
            selectedCompartment: selectedCompartment,
            selectedStorage: selectedStorage
        )
    }

    /// Aggregates every input `sections` derives from. `InventoryItem` is
    /// id-only Equatable, so store content enters as a full-field
    /// fingerprint: any visible change (consume, update, refresh, reorder)
    /// flips it.
    private struct FilterKey: Hashable {
        let itemsFingerprint: Int
        let searchText: String
        let selectedCompartment: Compartment?
        let selectedStorage: String?
        let archivedIDs: Set<Int>
    }

    private var filterKey: FilterKey {
        var hasher = Hasher()
        for item in store.items {
            hasher.combine(item.id)
            hasher.combine(item.barcode)
            hasher.combine(item.name)
            hasher.combine(item.brand)
            hasher.combine(item.expirationDate)
            hasher.combine(item.isEstimated)
            hasher.combine(item.category)
            hasher.combine(item.imageURL)
            hasher.combine(item.createdAt)
            hasher.combine(item.quantity)
            hasher.combine(item.status)
            hasher.combine(item.source)
            hasher.combine(item.productType)
            hasher.combine(item.storageLocation)
        }
        return FilterKey(
            itemsFingerprint: hasher.finalize(),
            searchText: searchText,
            selectedCompartment: selectedCompartment,
            selectedStorage: selectedStorage,
            archivedIDs: store.archivedIDs
        )
    }

    private static func sections(
        items: [InventoryItem],
        archivedIDs: Set<Int>,
        searchText: String,
        selectedCompartment: Compartment?,
        selectedStorage: String?
    ) -> [(ItemStatus, [InventoryItem])] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter {
            !archivedIDs.contains($0.id) && $0.matches(query, compartment: selectedCompartment, storage: selectedStorage)
        }
        let grouped = Dictionary(grouping: filtered) {
            ItemStatus.from(statusString: $0.status)
        }
        return [ItemStatus.expiringSoon, .expired, .ok].compactMap { status in
            guard let items = grouped[status], !items.isEmpty else { return nil }
            return (status, items)
        }
    }

    private func compartmentGroups(for items: [InventoryItem]) -> [(Compartment, [InventoryItem])] {
        let grouped = Dictionary(grouping: items, by: \.compartment)
        return Compartment.supermarketOrder.compactMap { comp in
            guard let arr = grouped[comp], !arr.isEmpty else { return nil }
            return (comp, arr)
        }
    }

    private func binding(for status: ItemStatus, comp: Compartment) -> Binding<Bool> {
        let key = "\(status.rawValue)#\(comp.rawValue)"
        return Binding(
            get: { expandedCompartments.contains(key) },
            set: { expanded in
                if expanded { expandedCompartments.insert(key) }
                else { expandedCompartments.remove(key) }
            }
        )
    }

    var body: some View {
        @Bindable var storeBindable = store

        ZStack {
            Color.pantryCream.ignoresSafeArea()

            List {
                inventoryListContent
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.pantryCream)
            .listSectionSpacing(12)
        }
        .searchable(text: $searchText, prompt: "Cerca in dispensa")
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await store.refresh()
        }
        // O2/T13: offline → pill discreta (mai banner rosso); errori veri → banner
        // che si auto-chiude. Monitor già avviato da InventoryStore.init.
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                if store.isOffline {
                    OfflinePill()
                        .padding(.vertical, 6)
                }
                if let error = store.error {
                    BannerView(message: error.localizedDescription, style: .error, autoDismiss: true) {
                        storeBindable.error = nil
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .shoppingConfirmation($shoppingMessage)
        .sheet(item: $shoppingItem) { item in
            ShoppingEntrySheet(name: item.name, category: item.category ?? "") { shoppingMessage = $0 }
        }
        .onChange(of: store.selectedPantryId) {
            clearFilters()
            showDetailItem = nil
            shoppingItem = nil
        }
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .toolbar {
            // Leading: gestione dispense (selezione + gestione).
            ToolbarItem(placement: .topBarLeading) {
                pantryPickerMenu
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showScanner = true
                } label: {
                    Image(systemName: "barcode.viewfinder")
                }
                .tint(Color.pantryMoss)
                .accessibilityLabel("Scansiona codice a barre")
            }
            // Unico Menu overflow puntini.
            ToolbarItem(placement: .topBarTrailing) {
                overflowMenu
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(item: $showDetailItem) { item in
            ItemDetailView(item: item)
        }
        .sheet(isPresented: $showScanner) {
            ScannerViewWrapper()
        }
        .sheet(isPresented: $showManual) {
            NavigationStack {
                ManualEntryView(initialName: manualPrefillName, initialCategory: manualPrefillCategory, initialBarcode: manualPrefillBarcode)
            }
        }
        .onChange(of: showManual) { _, presented in
            if !presented { manualPrefillName = ""; manualPrefillCategory = ""; manualPrefillBarcode = "" }
        }
        .sheet(isPresented: $showManagePantries) {
            managePantriesSheet
        }
        .sheet(isPresented: $showCreatePantry) {
            createPantrySheet
        }
        .sheet(isPresented: $showInviteMembers) {
            InviteMembersSheet()
        }
        .sheet(isPresented: $showJoinPantry) {
            JoinPantrySheet()
        }
        .sheet(isPresented: $showHistorySheet) {
            historySheet
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog(
            "Elimina dispensa?",
            isPresented: $showDeletePantryConfirm,
            titleVisibility: .visible
        ) {
            Button("Elimina", role: .destructive) {
                Task { await store.deletePantry(id: store.selectedPantryId) }
            }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("La dispensa \(store.selectedPantryName) verrà eliminata.")
        }
        .task {
            await store.fetchPantries()
        }
        .task(id: store.selectedPantryId) {
            pantrySuggestions = []
            await store.refresh()
        }
        .task(id: filterKey) {
            cachedSections = Self.sections(
                items: store.items,
                archivedIDs: store.archivedIDs,
                searchText: searchText,
                selectedCompartment: selectedCompartment,
                selectedStorage: selectedStorage
            )
        }
        .task(id: searchText) {
            pantrySuggestions = []
            let trimmed = searchText.trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 2 else { pantrySuggestions = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            do {
                let results = try await APIClient.shared.fetchSuggestions(q: trimmed, scope: "pantry")
                guard !Task.isCancelled else { return }
                pantrySuggestions = results
            } catch {
                guard !Task.isCancelled else { return }
                pantrySuggestions = []
            }
        }
    }

    // MARK: - Menu overflow (estratto dal body: alleggerisce il type-check)

    private var overflowMenu: some View {
        Menu {
            Button {
                showManual = true
            } label: {
                Label("Inserimento manuale", systemImage: "pencil")
            }

            Button {
                showInviteMembers = true
            } label: {
                Label("Invita membri", systemImage: "person.badge.plus")
            }
            .accessibilityLabel("Invita membri")
            .accessibilityHint("Apri inviti e membri: chi ha il link può unirsi")

            Button {
                showJoinPantry = true
            } label: {
                Label("Unisciti a una dispensa", systemImage: "link.badge.plus")
            }
            .accessibilityHint("Apri la schermata per unirti a una dispensa con un codice invito")

            Button {
                showSettings = true
            } label: {
                Label("Impostazioni", systemImage: "gearshape")
            }

            Button {
                showHistorySheet = true
            } label: {
                Label("Storico", systemImage: "clock.arrow.circlepath")
            }
            .accessibilityLabel("Storico consumati")
            .accessibilityHint("Mostra i consumi registrati")

            Button {
                Task { await store.exportMarkdown() }
            } label: {
                Label("Esporta dispensa", systemImage: "square.and.arrow.up")
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .tint(Color.pantryMoss)
        .accessibilityLabel("Altre azioni dispensa")
    }

    // MARK: - Pantry picker + gestione

    private var pantryPickerMenu: some View {
        @Bindable var storeBindable = store
        return Menu {
            Picker("Dispensa", selection: $storeBindable.selectedPantryId) {
                ForEach(store.pantries) { pantry in
                    Text(pantry.name).tag(pantry.id)
                }
            }
            Divider()
            Button {
                showCreatePantry = true
            } label: {
                Label("Nuova dispensa", systemImage: "plus")
            }
            .accessibilityHint("Crea una nuova dispensa e la seleziona")
            Button {
                showManagePantries = true
            } label: {
                Label("Gestisci dispense", systemImage: "folder.badge.gearshape")
            }
            Button(role: .destructive) {
                showDeletePantryConfirm = true
            } label: {
                Label("Elimina dispensa", systemImage: "trash")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "house.fill")
                Text(store.selectedPantryName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.pantryMoss)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.pantryMoss)
            }
        }
        .tint(Color.pantryMoss)
        .accessibilityLabel("Gestione dispense, \(store.selectedPantryName)")
        .accessibilityHint("Scegli la dispensa, creala, gestisci l'elenco o elimina quella corrente")
    }

    private var managePantriesSheet: some View {
        NavigationStack {
            List {
                ForEach(store.pantries) { pantry in
                    HStack {
                        Text(pantry.name)
                        Spacer()
                        if pantry.id == store.selectedPantryId {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.pantryMoss)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.selectPantry(pantry.id)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            pendingDeletePantry = pantry
                            showManageDeleteConfirm = true
                        } label: {
                            Label("Elimina", systemImage: "trash")
                        }
                    }
                }
            }
            .pantryForm()
            .navigationTitle("Gestisci dispense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") {
                        showManagePantries = false
                    }
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .confirmationDialog(
                "Elimina dispensa?",
                isPresented: $showManageDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Elimina", role: .destructive) {
                    if let pantry = pendingDeletePantry {
                        Task {
                            await store.deletePantry(id: pantry.id)
                        }
                        pendingDeletePantry = nil
                    }
                }
                Button("Annulla", role: .cancel) { pendingDeletePantry = nil }
            } message: {
                Text("La dispensa verrà eliminata definitivamente.")
            }
        }
    }

    private var createPantrySheet: some View {
        NavigationStack {
            Form {
                Section("Nome dispensa") {
                    TextField("Es. Dispensa estiva", text: $newPantryName)
                        .accessibilityLabel("Nome dispensa")
                        .autocorrectionDisabled()
                    if store.isOffline {
                        Text("Non disponibile offline")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .pantryForm()
            .navigationTitle("Nuova dispensa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") {
                        showCreatePantry = false
                        newPantryName = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crea") {
                        guard !isCreatingPantry else { return }
                        isCreatingPantry = true
                        Task {
                            let name = newPantryName.trimmingCharacters(in: .whitespaces)
                            await store.createPantry(name: name.isEmpty ? "Dispensa" : name)
                            isCreatingPantry = false
                            showCreatePantry = false
                            newPantryName = ""
                        }
                    }
                    .tint(Color.pantryMoss)
                    .disabled(isCreatingPantry || store.isOffline)
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            // Sheet chiusa via swipe durante il Task: niente flag bloccato a true.
            .onDisappear { isCreatingPantry = false }
        }
    }

    // MARK: - Suggerimenti dispensa (scope pantry)

    private var pantrySuggestionsSection: some View {
        Section {
            ForEach(pantrySuggestions) { sug in
                pantrySuggestionRow(for: sug)
            }
        } header: {
            Label("Suggerimenti", systemImage: "lightbulb")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.pantryMoss)
                .textCase(nil)
        }
        .listSectionSeparator(.hidden, edges: .bottom)
    }

    private func pantrySuggestionRow(for sug: Suggestion) -> some View {
        Button {
            manualPrefillBarcode = sug.barcode
            manualPrefillName = sug.name
            manualPrefillCategory = sug.category ?? ""
            pantrySuggestions = []
            searchText = ""
            showManual = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sug.name)
                        .foregroundStyle(Color.textPrimary)
                        .font(.subheadline.weight(.medium))
                    if let cat = sug.category {
                        Text(CategoryRegistry.displayName(for: cat))
                            .font(.caption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                Spacer()
                Text("×\(sug.timesScanned)")
                    .font(.caption2)
                    .foregroundStyle(Color.textSecondary)
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(Color.pantryMoss)
            }
        }
        .accessibilityLabel("\(sug.name), \(sug.timesScanned) scansioni")
        .accessibilityHint("Tocca per inserire \(sug.name) con inserimento manuale")
    }

    // MARK: - Sezioni lista (estratte dal body: alleggeriscono il type-check)

    @ViewBuilder
    private var inventoryListContent: some View {
        let matches = groupedItems
        let sections = matches.filter { selectedStatus == nil || $0.0 == selectedStatus }
        let count = matches.reduce(0) { $0 + $1.1.count }
        let visibleCount = sections.reduce(0) { $0 + $1.1.count }
        let filtering = !searchText.isEmpty || selectedCompartment != nil || selectedStorage != nil
        if count > 0 || filtering || selectedStatus != nil {
            Section {
                VStack(spacing: 10) {
                    if searchText.isEmpty {
                        PantryHeader(
                            artwork: .preserves,
                            title: "Dispensa",
                            summary: selectedStatus != nil ? "\(visibleCount) di \(count) prodotti" :
                                count == 1 ? "1 prodotto" : "\(count) prodotti"
                        ) { showManual = true }
                    }
                    filterBar(matches: matches, count: count)
                }
                .pantryListInset()
            }
        }

        if sections.isEmpty {
            inventoryEmptySections(filtering: filtering || selectedStatus != nil)
        } else {
            ForEach(sections, id: \.0.rawValue) { status, items in
                statusSection(status: status, items: items)
            }
        }

        if !pantrySuggestions.isEmpty {
            pantrySuggestionsSection
        }
    }

    private func clearFilters() {
        searchText = ""
        selectedCompartment = nil
        selectedStorage = nil
        selectedStatus = nil
    }

    private func inventoryEmptySections(filtering: Bool) -> some View {
        Section {
            if filtering {
                EmptyStateView(
                    title: "Nessun risultato",
                    message: "Prova un altro nome o modifica i filtri."
                ) {
                    if let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty {
                        Button {
                            manualPrefillName = query
                            clearFilters()
                            showManual = true
                        } label: {
                            Label("Aggiungi “\(query)”", systemImage: "plus").lineLimit(2)
                        }
                        .buttonStyle(PantryActionStyle())
                    }
                    Button("Azzera filtri", action: clearFilters)
                        .buttonStyle(PantryActionStyle(secondary: true))
                }
                .pantryListInset()
            } else if store.isLoading {
                ProgressView("Caricamento dispensa…")
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .pantryListInset()
            } else {
                EmptyStateView(
                    artwork: .preserves,
                    title: "La tua dispensa",
                    message: "Aggiungi il primo prodotto per tenere d’occhio le scorte e le scadenze."
                ) {
                    Button { showScanner = true } label: {
                        Label("Scansiona codice a barre", systemImage: "barcode.viewfinder")
                    }
                    .buttonStyle(PantryActionStyle())
                    Button { showManual = true } label: {
                        Label("Inserimento manuale", systemImage: "pencil")
                    }
                    .buttonStyle(PantryActionStyle(secondary: true))
                }
                .pantryListInset()
            }
        }
    }

    private func statusSection(status: ItemStatus, items: [InventoryItem]) -> some View {
        Section {
            if groupByCompartment && selectedCompartment == nil && searchText.isEmpty {
                ForEach(compartmentGroups(for: items), id: \.0.rawValue) { compartment, cItems in
                    compartmentGroup(status: status, compartment: compartment, items: cItems)
                }
            } else {
                ForEach(items) { item in
                    selectableInventoryRow(for: item)
                }
            }
        } header: {
            if selectedStatus == nil {
                HStack(spacing: 8) {
                    Image(systemName: status.symbol)
                        .foregroundStyle(status.color)
                    Text(status.sectionTitle)
                        .font(.system(.title3, design: .serif, weight: .bold))
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                    Text("\(items.count)")
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(status.color)
                }
                .accessibilityElement(children: .combine)
                .textCase(nil)
                .padding(.vertical, 4)
            }
        }
    }

    private func compartmentGroup(status: ItemStatus, compartment: Compartment, items: [InventoryItem]) -> some View {
        PantryDisclosureGroup(
            title: compartment.label,
            icon: compartment.icon,
            count: items.count,
            tone: tone(for: status),
            isExpanded: binding(for: status, comp: compartment)
        ) {
            ForEach(items) { item in
                selectableInventoryRow(for: item)
            }
        }
    }

    private func tone(for status: ItemStatus) -> PantryTone {
        switch status {
        case .ok: .ok
        case .expiringSoon: .soon
        case .expired: .expired
        }
    }

    // MARK: - Riga selezionabile (estratta dal body: alleggerisce il type-check)

    private func selectableInventoryRow(for item: InventoryItem) -> some View {
        Button { showDetailItem = item } label: {
            InventoryRowView(item: item)
                .multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
        // T8: consumo atomico server-side; no full-swipe per gesto intuitivo.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                Task { await store.delete(id: item.id) }
            } label: {
                Label("Elimina", systemImage: "trash")
            }
            .tint(Color.statusExpired)
            .accessibilityLabel("Elimina \(item.name)")
            .accessibilityHint("Elimina il prodotto dalla dispensa")
            addToShoppingButton(item)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                Task { await store.consume(item: item) }
            } label: {
                Label("Consumato", systemImage: "fork.knife")
            }
            .tint(Color.statusFresh)
            .accessibilityLabel("Segna consumato \(item.name)")
            .accessibilityHint("Consuma una unità sul server")
        }
        .contextMenu {
            addToShoppingButton(item)
            Button {
                Task { await store.consume(item: item) }
            } label: {
                Label("Consumato", systemImage: "fork.knife")
            }
            .accessibilityLabel("Segna consumato \(item.name)")
            Button(role: .destructive) {
                Task { await store.delete(id: item.id) }
            } label: {
                Label("Elimina", systemImage: "trash")
            }
            .accessibilityLabel("Elimina \(item.name)")
        }
        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        .listRowBackground(Color.surface)
    }

    private func addToShoppingButton(_ item: InventoryItem) -> some View {
        Button { shoppingItem = item } label: {
            Label("Spesa", systemImage: "cart.badge.plus")
        }
        .tint(Color.pantryMoss)
        .accessibilityLabel("Aggiungi \(item.name) alla spesa")
    }

    // MARK: - Storico consumati (sheet da menu ellipsis)

    private var historySheet: some View {
        NavigationStack {
            Group {
                if store.archivedIDs.isEmpty {
                    ContentUnavailableView(
                        "Nessuno storico",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("I prodotti consumati fino a zero appariranno qui.")
                    )
                } else {
                    List {
                        ForEach(store.archivedIDs.sorted(), id: \.self) { id in
                            Section(header: Text(sectionTitle(for: id))) {
                                if let events = store.history[id] {
                                    if events.isEmpty {
                                        Text("Nessun consumo registrato.")
                                            .font(.caption)
                                            .foregroundStyle(Color.textSecondary)
                                    } else {
                                        ForEach(events) { event in
                                            HStack(spacing: 8) {
                                                Image(systemName: "fork.knife")
                                                    .font(.caption2)
                                                    .foregroundStyle(Color.pantryMoss)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text("\(abs(event.delta)) × \(event.nameSnapshot)")
                                                        .font(.caption.weight(.medium))
                                                        .foregroundStyle(Color.textPrimary)
                                                    Text(event.createdAt.formatted(date: .abbreviated, time: .shortened))
                                                        .font(.caption2)
                                                        .foregroundStyle(Color.textSecondary)
                                                }
                                                Spacer()
                                            }
                                            .padding(.vertical, 2)
                                        }
                                    }
                                } else {
                                    HStack(spacing: 6) {
                                        ProgressView()
                                            .controlSize(.mini)
                                        Text("Caricamento storico…")
                                            .font(.caption)
                                            .foregroundStyle(Color.textSecondary)
                                    }
                                    .task {
                                        await store.fetchHistory(itemId: id)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .pantryForm()
            .navigationTitle("Storico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") {
                        showHistorySheet = false
                    }
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
    }

    private func sectionTitle(for id: Int) -> String {
        store.history[id]?.first?.nameSnapshot ?? "Prodotto #\(id)"
    }

    // MARK: - Scadenze, reparti e conservazione

    private func filterBar(matches: [(ItemStatus, [InventoryItem])], count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                filterMenu
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ListScopeButton(title: "Tutti", count: count, showCount: false, selected: selectedStatus == nil) {
                            selectedStatus = nil
                        }
                        ForEach([ItemStatus.expiringSoon, .expired, .ok], id: \.self) { status in
                            let total = matches.first(where: { $0.0 == status })?.1.count ?? 0
                            if total > 0 || selectedStatus == status {
                                ListScopeButton(
                                    title: status.sectionTitle,
                                    count: total, tint: status.color, selected: selectedStatus == status
                                ) {
                                    selectedStatus = selectedStatus == status ? nil : status
                                }
                            }
                        }
                    }
                }
            }
            if selectedCompartment != nil || selectedStorage != nil {
                Button {
                    selectedCompartment = nil
                    selectedStorage = nil
                } label: {
                    HStack {
                        Text([selectedCompartment?.label, selectedStorage.map(CategoryRegistry.storageLabel(for:))]
                            .compactMap { $0 }.joined(separator: " · "))
                        Image(systemName: "xmark.circle.fill")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.pantryMoss)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Rimuovi i filtri per reparto e conservazione")
            }
        }
        .sensoryFeedback(.selection, trigger: selectedStatus)
    }

    private var filterMenu: some View {
        Menu {
            Picker("Reparto", selection: $selectedCompartment) {
                Text("Tutti i reparti").tag(nil as Compartment?)
                ForEach(Compartment.supermarketOrder, id: \.self) { department in
                    Label(department.label, systemImage: department.icon).tag(Optional(department))
                }
            }
            .pickerStyle(.menu)
            Picker("Conservazione", selection: $selectedStorage) {
                Text("Ovunque").tag(nil as String?)
                ForEach(CategoryRegistry.storageCodes, id: \.self) { code in
                    Label(CategoryRegistry.storageLabel(for: code),
                          systemImage: CategoryRegistry.storageIcon(for: code) ?? "cabinet").tag(Optional(code))
                }
            }
            .pickerStyle(.menu)
            Divider()
            Toggle("Raggruppa per reparto", isOn: $groupByCompartment)
            Button("Azzera filtri", action: clearFilters)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.headline)
                .foregroundStyle(Color.pantryMoss)
                .frame(width: 44, height: 44)
                .background(Color.pantryMoss.opacity(0.10), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filtri e raggruppamento")
    }
}
