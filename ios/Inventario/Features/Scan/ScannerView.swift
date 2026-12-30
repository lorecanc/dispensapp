import AVFoundation
import SwiftUI
import VisionKit

private struct ScannerView: UIViewControllerRepresentable {
    let capture: (String) -> Void
    let unavailable: () -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .balanced, recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false, isGuidanceEnabled: false, isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.parent = self
        guard !scanner.isScanning else { return }
        do { try scanner.startScanning() }
        catch { Task { @MainActor in unavailable() } }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.delegate = nil
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var parent: ScannerView
        init(_ parent: ScannerView) { self.parent = parent }

        func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            if case .barcode(let code) = item, let payload = code.payloadStringValue {
                parent.capture(payload)
            }
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            if let first = items.first { dataScanner(scanner, didTapOn: first) }
        }

        func dataScanner(_ scanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            parent.unavailable()
        }
    }
}

struct ScannerViewWrapper: View {
    var forShopping = false
    @Environment(InventoryStore.self) private var inventory
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var session = ScanSessionStore()
    @State private var acquired = ScanAcquiredController()
    @State private var editingItem: ScanQueueItem?
    @State private var manual = false
    @State private var paused = false
    @State private var camera: Camera = .checking
    @State private var code = ""
    @FocusState private var typing: Bool
    @State private var saving = false
    @State private var confirming = false
    @State private var batch: [ScanQueueItem] = []
    @State private var recentItem: InventoryItem?
    @State private var justSaved: [String: Date] = [:]
    @State private var discarding = false
    @State private var message = ""
    @State private var saveError: String?
    private enum Camera { case checking, ready, denied, unavailable }

    private var ready: [ScanQueueItem] { session.queue.filter(\.ready) }
    private var active: Bool {
        !paused && !typing && !manual && recentItem == nil && editingItem == nil && !saving && !confirming &&
        !discarding && saveError == nil && phase == .active
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !typing {
                        cameraPanel
                    }
                    codeField
                    if !message.isEmpty {
                        Text(message)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.pantryMoss)
                            .multilineTextAlignment(.center)
                    }
                    if session.queue.isEmpty {
                        emptyQueue
                    } else {
                        queue
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.appBackground)
            .navigationTitle(forShopping ? "Scanner spesa" : "Scanner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") {
                        if session.queue.isEmpty { dismiss() } else { discarding = true }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { manual = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("Inserimento manuale")
                }
                ToolbarItem(placement: .keyboard) {
                    Button("Fine") { typing = false }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !forShopping && !ready.isEmpty && !typing {
                    Button { batch = ready; confirming = true } label: {
                        if saving { ProgressView().tint(Color.pantryLinen) }
                        else {
                            Label(ready.count == 1 ? "Riepilogo · 1 prodotto" : "Riepilogo · \(ready.count) prodotti",
                                  systemImage: "checklist")
                        }
                    }
                    .buttonStyle(PantryActionStyle())
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(.bar)
                }
            }
            .disabled(saving)
        }
        .tint(Color.pantryMoss)
        .interactiveDismissDisabled(!session.queue.isEmpty || saving)
        .task(id: phase) { if phase == .active { await checkCamera() } }
        .sheet(item: $editingItem) { item in editor(item) }
        .sheet(item: $recentItem) { item in
            if forShopping {
                ShoppingEntrySheet(name: item.name, category: item.category ?? "") { message = $0 }
            } else {
                NavigationStack {
                    ScanPreviewSheet(result: .local(item)) { name in message = "\(name) in dispensa" }
                }
            }
        }
        .sheet(isPresented: $manual) {
            if forShopping {
                ShoppingEntrySheet(name: "") { message = $0 }
            } else {
                NavigationStack {
                    ScanPreviewSheet { name in message = "\(name) in dispensa" }
                }
            }
        }
        .alert("Chiudere lo scanner?", isPresented: $discarding) {
            Button("Continua", role: .cancel) {}
            Button("Scarta e chiudi", role: .destructive) { dismiss() }
        } message: { Text("I prodotti ancora in coda non verranno salvati.") }
        .sheet(isPresented: $confirming, onDismiss: { session.applyReview(batch) }) {
            BatchReview(items: $batch, pending: session.queue.count - batch.count) {
                guard !saving else { return }
                saving = true
                confirming = false
                Task { await saveAll() }
            }
        }
        .alert("Salvataggio interrotto", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK") { saveError = nil }
        } message: { Text(saveError ?? "") }
    }

    @ViewBuilder private var cameraPanel: some View {
        if camera == .ready {
            ZStack {
                Color(red: 0.06, green: 0.19, blue: 0.15)
                if active {
                    ScannerView { value in
                        guard active else { return }
                        if let saved = justSaved[value], Date().timeIntervalSince(saved) < 3 { return }
                        justSaved.removeAll()
                        capture(value)
                    } unavailable: { camera = .unavailable }
                        .overlay {
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(.white.opacity(0.85), lineWidth: 2)
                                .background(.white.opacity(0.04))
                                .overlay { Rectangle().fill(Color.mint).frame(height: 1.5).padding(.horizontal, 12) }
                                .padding(.horizontal, 28).padding(.vertical, 67)
                                .allowsHitTesting(false)
                        }
                }
                VStack {
                    HStack {
                        Spacer()
                        Button { paused.toggle() } label: {
                            Image(systemName: paused ? "play.fill" : "pause.fill")
                                .frame(width: 44, height: 44).background(.black.opacity(0.52), in: Circle())
                        }
                        .accessibilityLabel(paused ? "Riprendi fotocamera" : "Pausa fotocamera")
                    }
                    Spacer()
                    if let pill = acquired.pill {
                        ScanAcquiredOverlay(barcode: pill.barcode).id(pill.id)
                    } else {
                        Text(paused ? "Fotocamera in pausa" : "Inquadra un codice alla volta")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(.black.opacity(0.6), in: Capsule())
                    }
                }
                .foregroundStyle(.white)
                .padding(12)
            }
            .frame(height: typeSize.isAccessibilitySize ? 320 : 246)
            .clipShape(RoundedRectangle(cornerRadius: 26))
        } else if camera == .checking {
            ProgressView("Avvio fotocamera…").frame(minHeight: 116)
        } else if session.queue.isEmpty {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Cerca per codice")
                        .font(.system(.title2, design: .serif, weight: .bold))
                    Text(camera == .denied ? "Consenti l’accesso alla fotocamera o digita il codice." :
                            "Fotocamera non disponibile. Digita le cifre sotto il codice a barre.")
                        .font(.subheadline)
                    if camera == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("Apri impostazioni") { openURL(url) }
                            .buttonStyle(.bordered).tint(.white)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                if typeSize <= .xLarge {
                    (forShopping ? PantryArtwork.basket : .preserves).illustration.frame(width: 102, height: 100)
                }
            }
            .foregroundStyle(Color(red: 1, green: 0.97, blue: 0.88))
            .padding(20)
            .background(LinearGradient(colors: [Color(red: 0.075, green: 0.25, blue: 0.20),
                                                Color(red: 0.13, green: 0.39, blue: 0.30)],
                                       startPoint: .bottomLeading, endPoint: .topTrailing),
                        in: RoundedRectangle(cornerRadius: 25))
        }
    }

    private var codeField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: "barcode").font(.title2).foregroundStyle(Color.pantryMoss)
                TextField("Codice a barre", text: $code, prompt: Text("Codice a barre").foregroundColor(.textSecondary))
                    .keyboardType(.numberPad)
                    .focused($typing)
                    .monospacedDigit()
                    .onSubmit { capture(code) }
                    .onChange(of: code) { _, value in
                        code = value.filter { !$0.isWhitespace && $0 != "-" }
                    }
                if !code.isEmpty {
                    Button { code = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSecondary)
                    }.accessibilityLabel("Cancella codice")
                }
                Button { capture(code) } label: {
                    Image(systemName: "arrow.right").font(.headline)
                        .foregroundStyle(Color.pantryLinen)
                        .frame(width: 44, height: 44)
                        .background(Color.pantryMoss.opacity(ScanResult.validCode(code) ? 1 : 0.45), in: Circle())
                }
                .disabled(!ScanResult.validCode(code))
                .accessibilityLabel("Cerca prodotto")
            }
            .padding(.leading, 17).padding(.trailing, 9).padding(.vertical, 9)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(typing ? Color.pantryMoss : Color.borderTerra))
            if typing || (!code.isEmpty && !ScanResult.validCode(code)) {
                Text("Da 8 a 14 cifre · \(code.count) inserite").font(.footnote).foregroundStyle(Color.textSecondary)
            }
        }
    }

    private var recent: [InventoryItem] {
        var seen = Set<String>()
        return Array(inventory.items.sorted { $0.createdAt > $1.createdAt }.filter {
            guard let barcode = $0.barcode, ScanResult.validCode(barcode) else { return false }
            return seen.insert(barcode).inserted
        }.prefix(4))
    }

    private var emptyQueue: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !recent.isEmpty && !typing {
                Text("Aggiungi di nuovo")
                    .font(.system(.title2, design: .serif, weight: .bold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(recent) { item in
                            Button { recentItem = item } label: {
                                VStack(alignment: .leading, spacing: 9) {
                                    HStack {
                                        CachedThumbnail(url: item.imageURL.flatMap(URL.init(string:)), side: 46, category: item.category)
                                        Spacer()
                                        Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Color.pantryMoss)
                                    }
                                    Text(item.name).font(.subheadline.bold()).lineLimit(2, reservesSpace: true)
                                }
                                .frame(width: 116, alignment: .leading)
                                .padding(12)
                                .background(Color.surface, in: RoundedRectangle(cornerRadius: 19))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else if !typing {
                Label(forShopping ? "Scegli la lista" : "Più prodotti insieme", systemImage: "square.stack.3d.up")
                    .font(.headline)
                Text(forShopping ? "Dopo la ricerca scegli la lista e la quantità." :
                     "Aggiungi un codice alla volta. Potrai rivedere quantità e scadenze prima di salvare.")
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
            }
            Button { manual = true } label: {
                Label("Inserisci senza codice", systemImage: "square.and.pencil")
            }
            .buttonStyle(PantryActionStyle(secondary: true))
        }
        .foregroundStyle(Color.textPrimary)
        .padding(.top, 8)
    }

    private var queue: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("In coda").font(.system(.title2, design: .serif, weight: .bold))
                Spacer()
                Text("\(session.queue.count) / \(session.maxQueueSize)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.textSecondary)
            }
            ForEach(session.queue.reversed()) { item in
                ScanQueueRow(item: item, forShopping: forShopping) {
                    editingItem = item
                } remove: {
                    session.delete(id: item.id)
                    message = ""
                } retry: {
                    Task { await fetch(item.id, code: item.barcode) }
                } change: { delta in
                    guard let i = session.queue.firstIndex(where: { $0.id == item.id }) else { return }
                    session.queue[i].quantity = min(99, max(1, session.queue[i].quantity + delta))
                }
            }
        }
    }

    @ViewBuilder private func editor(_ item: ScanQueueItem) -> some View {
        if forShopping {
            ShoppingEntrySheet(name: item.result?.productName ?? "", category: item.result?.category ?? "",
                               quantity: item.quantity) { summary in
                justSaved[item.barcode] = Date()
                session.delete(id: item.id)
                message = summary
            }
        } else {
            let result = item.result ?? ScanResult(barcode: item.barcode, name: nil, brand: nil, categories: [],
                                                   imageURL: nil, found: false, message: nil, provider: "offline")
            NavigationStack {
                ScanPreviewSheet(result: result, initialQuantity: item.quantity, initialExpiry: item.expiration) { name in
                    justSaved[item.barcode] = Date()
                    session.delete(id: item.id)
                    message = "\(name) in dispensa"
                }
            }
        }
    }

    private func checkCamera() async {
        guard DataScannerViewController.isSupported else { camera = .unavailable; return }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        guard !Task.isCancelled else { return }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            camera = .denied
            return
        }
        camera = DataScannerViewController.isAvailable ? .ready : .unavailable
    }

    private func capture(_ value: String) {
        guard !saving, ScanResult.validCode(value) else {
            message = "Usa un codice da 8 a 14 cifre."
            return
        }
        typing = false
        if let index = session.queue.firstIndex(where: { $0.barcode == value }) {
            let existing = session.queue.remove(at: index)
            session.queue.append(existing)
            message = "Già in coda. Usa + per aumentare la quantità."
            code = ""
            return
        }
        guard let id = session.enqueue(value) else {
            message = session.queue.count >= session.maxQueueSize ? "Coda piena. Salva o rimuovi un prodotto." : "Codice appena letto."
            return
        }
        message = ""
        code = ""
        acquired.show(barcode: value)
        Task { await fetch(id, code: value) }
    }

    private func fetch(_ id: UUID, code: String) async {
        if !inventory.isOffline { await session.fetch(id: id) }
        else { session.updateState(id: id, to: .error, errorMessage: "Sei offline") }
        guard let item = session.queue.first(where: { $0.id == id }),
              item.state == .notFound || item.state == .error,
              let local = inventory.items.first(where: { $0.barcode == code }) else { return }
        session.updateState(id: id, to: .found, result: .local(local))
    }

    private func saveAll() async {
        defer { saving = false }
        for item in batch {
            guard let product = item.result, let name = product.productName else { continue }
            let storage = product.provider == "local" ? inventory.items.first { $0.barcode == item.barcode }?.storageLocation : nil
            await inventory.addProduct(product, name: name, brand: product.brand, category: product.category,
                                       quantity: item.quantity, expiration: item.expiration, storage: storage)
            if let error = inventory.error {
                saveError = "\(name) è ancora in coda. \(error.localizedDescription)"
                return
            }
            justSaved[item.barcode] = Date()
            session.delete(id: item.id)
        }
        message = batch.count == 1 ? "1 prodotto in dispensa" : "\(batch.count) prodotti in dispensa"
    }
}

private struct ScanQueueRow: View {
    let item: ScanQueueItem
    let forShopping: Bool
    let edit: () -> Void
    let remove: () -> Void
    let retry: () -> Void
    let change: (Int) -> Void

    private var loading: Bool { item.state == .pending || item.state == .loading }
    private var title: String {
        if loading { return "Ricerca in corso…" }
        if item.state == .error { return "Ricerca non riuscita" }
        return item.result?.productName ?? "Prodotto da completare"
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button(action: edit) {
                    HStack(spacing: 12) {
                        if loading {
                            ProgressView().frame(width: 52, height: 52)
                        } else {
                            CachedThumbnail(url: item.result?.imageURL.flatMap(URL.init(string:)), side: 52,
                                            category: item.result?.category)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title).font(.headline).foregroundStyle(Color.textPrimary)
                            let subtitle = [item.result?.brand, item.result?.packageQuantity].compactMap { $0?.nilIfEmpty }.joined(separator: " · ")
                            Text(item.result?.provider == "local" ? "Dalla tua dispensa" : subtitle.nilIfEmpty ?? item.barcode)
                                .font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(loading)
                Button(role: .destructive, action: remove) {
                    Image(systemName: "xmark").font(.subheadline.bold()).foregroundStyle(Color.textSecondary)
                        .frame(width: 40, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Rimuovi \(title)")
            }
            if item.state == .error {
                Text(item.errorMessage == "Sei offline" ? "Sei offline. Inserisci il nome per continuare." :
                        "Riprova o inserisci il nome manualmente.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.footnote).foregroundStyle(Color.textSecondary)
            }
            if !loading {
                Divider()
                HStack {
                    Button(action: edit) {
                        Label(item.ready ? (forShopping ? "Scegli lista" : "Rivedi") : "Completa",
                              systemImage: item.ready ? (forShopping ? "cart" : "calendar") : "square.and.pencil")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    Spacer()
                    if item.state == .error {
                        Button("Riprova", action: retry)
                    } else {
                        HStack(spacing: 0) {
                            Button { change(-1) } label: { Image(systemName: "minus").frame(width: 44, height: 44) }
                                .disabled(item.quantity == 1).accessibilityLabel("Diminuisci quantità")
                            Text("\(item.quantity)").font(.headline.monospacedDigit()).frame(minWidth: 27)
                            Button { change(1) } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                                .disabled(item.quantity == 99).accessibilityLabel("Aumenta quantità")
                        }
                        .background(Color.pantryMoss.opacity(0.09), in: Capsule())
                    }
                }
            }
        }
        .padding(14)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 23))
    }
}


private struct BatchReview: View {
    @Binding var items: [ScanQueueItem]
    let pending: Int
    let save: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    private var units: Int { items.reduce(0) { $0 + $1.quantity } }
    private var estimates: Int { items.filter { $0.expiration == nil }.count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(items.count == 1 ? "1 prodotto" : "\(items.count) prodotti")
                                .font(.system(.title, design: .serif, weight: .bold))
                            Text("\(units) unità in totale").font(.subheadline.weight(.medium))
                            Label(estimates == 0 ? "Tutte le date inserite" :
                                    (estimates == 1 ? "1 data stimata" : "\(estimates) date stimate"),
                                  systemImage: estimates == 0 ? "checkmark.circle" : "calendar.badge.clock")
                                .font(.footnote.bold())
                        }
                        Spacer(minLength: 0)
                        if !size.isAccessibilitySize {
                            PantryArtwork.basket.illustration.frame(width: 105, height: 85)
                        }
                    }
                    .foregroundStyle(Color(red: 1, green: 0.97, blue: 0.88))
                    .padding(18)
                    .background(LinearGradient(colors: [Color(red: 0.075, green: 0.25, blue: 0.20),
                                                         Color(red: 0.13, green: 0.39, blue: 0.30)],
                                               startPoint: .bottomLeading, endPoint: .topTrailing),
                                in: RoundedRectangle(cornerRadius: 24))
                    .pantryListInset()
                }
                if pending > 0 {
                    Label(pending == 1 ? "Un altro prodotto resterà in coda." : "Altri \(pending) prodotti resteranno in coda.",
                          systemImage: "tray.full")
                        .font(.subheadline).foregroundStyle(Color.textSecondary)
                        .pantryListInset()
                }
                ForEach($items) { $item in
                    Section {
                        HStack(spacing: 12) {
                            CachedThumbnail(url: item.result?.imageURL.flatMap(URL.init(string:)), side: 52,
                                            category: item.result?.category)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.result?.productName ?? item.barcode).font(.headline)
                                let category = item.result?.category ?? ""
                                let place = CategoryRegistry.storageLocation(for: category)
                                if item.result?.provider == "local" {
                                    Text("Dalla tua dispensa").font(.footnote).foregroundStyle(Color.textSecondary)
                                } else {
                                    Label(CategoryRegistry.storageLabel(for: place),
                                          systemImage: CategoryRegistry.storageIcon(for: place) ?? "archivebox")
                                        .font(.footnote.weight(.medium)).foregroundStyle(Color.pantryMoss)
                                }
                            }
                        }
                        QuantityStepper(quantity: $item.quantity)
                        DisclosureGroup {
                            ExpiryPicker(date: $item.expiration, estimated: true, category: item.result?.category ?? "")
                        } label: {
                            HStack {
                                Text("Scadenza").foregroundStyle(Color.textPrimary)
                                Spacer()
                                Text(expiryLabel(item))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(item.expiration == nil ? Color.textSecondary : Color.pantryMoss)
                            }
                        }
                    }
                }
            }
            .listSectionSpacing(14)
            .contentMargins(.top, 10, for: .scrollContent)
            .pantryForm()
            .navigationTitle("Riepilogo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Indietro") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) {
                    Label("Salva in dispensa", systemImage: "checkmark")
                }
                .buttonStyle(PantryActionStyle())
                .disabled(items.isEmpty)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
    }

    private func expiryLabel(_ item: ScanQueueItem) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "it_IT"))
        if let date = item.expiration { return date.formatted(format) }
        guard let date = CategoryRegistry.estimatedExpiry(for: item.result?.category ?? "") else { return "Stimata" }
        return "Stima · \(date.formatted(format))"
    }
}
