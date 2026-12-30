import PhotosUI
import SwiftUI

struct ScanPreviewSheet: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var initialName = ""
    var initialCategory = ""
    var initialBarcode = ""
    var result: ScanResult?
    var initialQuantity = 1
    var initialExpiry: Date?
    var reviewed: ProductEdits?
    var onReview: ((ProductEdits, Int, Date?) -> Void)?
    var onSaved: ((String) -> Void)?

    @State private var scanResult: ScanResult?
    @State private var name = ""
    @State private var brand = ""
    @State private var selectedCategory = ""
    @State private var location: String?
    @State private var expirationDate: Date?
    @State private var suggestions: [Suggestion] = []
    @State private var initialized = false
    @State private var lastSaved = ""
    @State private var savedCount = 0
    @FocusState private var naming: Bool
    @State private var quantity = 1
    @State private var isSaving = false
    @State private var showError = false
    @State private var errorMessage = ""

    @State private var showContribute = false
    @State private var contributeName = ""
    @State private var contributeBrands = ""
    @State private var contributeQuantity = ""
    @State private var contributeCategories = ""
    @State private var contributeLabels = ""
    @State private var contributeGenericName = ""
    @State private var contributeComment = ""
    @State private var consentCCBYSA = false
    @State private var contributeLoading = false
    @State private var contributeSuccessMessage: String?
    @State private var contributeError: APIError?
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var photoFilename = "foto.jpg"
    @State private var selectedImageField = "front_it"
    @State private var photoLoading = false
    @State private var photoSuccessMessage: String?
    @State private var photoError: APIError?

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var busy: Bool { isSaving || contributeLoading || photoLoading }

    private var edits: ProductEdits {
        ProductEdits(name: trimmed, brand: brand.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                     category: selectedCategory.nilIfEmpty, storage: location)
    }

    private var stock: Int {
        store.items.stockCount(barcode: scanResult?.barcode, name: trimmed, brand: brand)
    }

    var body: some View {
        Form {
            Section {
                ProductBanner(result: scanResult, name: trimmed, category: selectedCategory,
                              lastSaved: trimmed.isEmpty ? lastSaved : "")
                    .environment(\.colorScheme, .dark)
                    .pantryListInset()
            }
            Section {
                Label {
                    TextField("Nome del prodotto", text: $name, prompt: Text("Nome del prodotto").foregroundColor(.textSecondary))
                        .focused($naming)
                        .autocorrectionDisabled()
                        .accessibilityHint("Campo obbligatorio")
                        .submitLabel(.done)
                } icon: { Image(systemName: "tag").foregroundStyle(Color.pantryMoss) }
                if naming && scanResult == nil {
                    ForEach(suggestions.prefix(4)) { suggestion in
                        Button {
                            naming = false
                            choose(name: suggestion.name, category: suggestion.category, code: suggestion.barcode)
                        } label: {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath")
                                Text(suggestion.name)
                                Spacer()
                                if let key = suggestion.category {
                                    Text(CategoryRegistry.displayName(for: key)).font(.caption)
                                }
                            }
                            .font(.subheadline)
                        }
                    }
                }
                Label {
                    TextField("Marca (facoltativa)", text: $brand, prompt: Text("Marca (facoltativa)").foregroundColor(.textSecondary)).autocorrectionDisabled()
                } icon: { Image(systemName: "storefront").foregroundStyle(Color.pantryMoss) }
                QuantityStepper(quantity: $quantity)
                if stock > 0 {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(scanResult == nil ? "\(stock) unità con questo nome" : "\(stock) unità in dispensa")
                                .font(.subheadline.weight(.semibold))
                            Text("Salvando aggiungi un lotto separato.")
                                .font(.footnote).foregroundStyle(Color.textSecondary)
                        }
                    } icon: { Image(systemName: "square.stack.3d.up").foregroundStyle(Color.pantryMoss) }
                }
                if let scanResult, result == nil {
                    Button("Scollega codice \(scanResult.barcode)") {
                        self.scanResult = nil
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
            Section {
                ProductStorage(category: $selectedCategory, location: $location)
            }
            Section {
                ExpiryPicker(date: $expirationDate, estimated: scanResult != nil || !selectedCategory.isEmpty,
                             category: selectedCategory)
            }
            if let scanResult, scanResult.provider == nil && scanResult.needsEnrichment {
                contributeSection(barcode: scanResult.barcode)
            }
        }
        .listSectionSpacing(12)
        .contentMargins(.top, 10, for: .scrollContent)
        .pantryForm()
        .scrollDismissesKeyboard(.interactively)
        .disabled(isSaving)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Button {
                    Task { await saveItem() }
                } label: {
                    if isSaving {
                        ProgressView().tint(Color.pantryLinen)
                    } else {
                        Label("Salva in dispensa", systemImage: "checkmark")
                    }
                }
                .buttonStyle(PantryActionStyle())
                if let onReview {
                    Button {
                        guard !busy, !trimmed.isEmpty else { return }
                        onReview(edits, quantity, expirationDate)
                        dismiss()
                    } label: {
                        Label("Aggiorna in coda", systemImage: "tray.and.arrow.down")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityHint("Conserva i dati per il salvataggio di gruppo")
                } else if result == nil && !trimmed.isEmpty {
                    Button {
                        Task { await saveItem(another: true) }
                    } label: {
                        Label("Salva e continua", systemImage: "plus.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .tint(Color.pantryMoss)
            .disabled(trimmed.isEmpty || busy)
            .padding(.horizontal, 20)
            .padding(.vertical, 9)
            .background(.bar)
        }
        .sensoryFeedback(.success, trigger: savedCount)
        .interactiveDismissDisabled(busy)
        .navigationTitle(result == nil ? "Nuovo prodotto" : "Rivedi prodotto")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(savedCount > 0 && trimmed.isEmpty ? "Fine" : "Annulla") { dismiss() }.disabled(busy)
            }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            quantity = initialQuantity
            expirationDate = initialExpiry
            if let result {
                scanResult = result
                if let reviewed {
                    name = reviewed.name
                    brand = reviewed.brand ?? ""
                    selectedCategory = reviewed.category ?? ""
                    location = reviewed.storage
                    return
                }
                name = result.productName ?? ""
                brand = result.brand ?? ""
                selectedCategory = result.category ?? ""
                if result.provider == "local" {
                    location = store.items.first { $0.barcode == result.barcode }?.storageLocation
                }
            } else {
                choose(name: initialName, category: initialCategory, code: initialBarcode)
            }
        }
        .task(id: naming ? trimmed : "") {
            suggestions = []
            guard naming, trimmed.count >= 2, scanResult == nil else { return }
            do {
                try await Task.sleep(for: .milliseconds(300))
                let matches = try await store.client.fetchSuggestions(q: trimmed, scope: "pantry")
                try Task.checkCancellation()
                suggestions = matches
            } catch { /* Il modulo resta utilizzabile offline. */ }
        }
        .alert("Salvataggio non riuscito", isPresented: $showError) {
            Button("OK") { }
        } message: { Text(errorMessage) }
    }

    private func choose(name: String, category: String?, code: String) {
        self.name = name
        selectedCategory = category.flatMap { CategoryRegistry.validCategoryKeys.contains($0) ? $0 : nil } ?? ""
        guard ScanResult.validCode(code) else { return }
        if let item = store.items.first(where: { $0.barcode == code }) {
            scanResult = .local(item)
            if brand.isEmpty { brand = item.brand ?? "" }
            location = item.storageLocation
            selectedCategory = scanResult?.category ?? selectedCategory
        } else {
            scanResult = ScanResult(barcode: code, name: name, brand: nil, categories: [], imageURL: nil,
                                    found: true, message: nil, suggestedCategory: selectedCategory, provider: "local")
        }
    }

    @ViewBuilder
    private func contributeSection(barcode: String) -> some View {
        Section("Contributo facoltativo") {
            if !showContribute {
                Text("I dati che invii a \(scanResult?.catalog ?? "Open Food Facts") saranno pubblici con licenza CC BY-SA / ODbL.")
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
                Button("Proponi una modifica") {
                    prefillContribute(from: scanResult)
                    showContribute = true
                }
                .accessibilityLabel("Proponi una modifica")
                .accessibilityHint("Apri il modulo di contribuzione")
            } else {
                TextField("Nome prodotto", text: $contributeName)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Nome prodotto da contribuire")
                TextField("Marca", text: $contributeBrands)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Marca da contribuire")
                TextField("Quantità (es. 500g)", text: $contributeQuantity)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Quantità da contribuire")
                TextField("Categorie (separate da virgola)", text: $contributeCategories, axis: .vertical)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Categorie da contribuire")
                TextField("Etichette (separate da virgola)", text: $contributeLabels, axis: .vertical)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Etichette da contribuire")
                TextField("Nome generico", text: $contributeGenericName)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Nome generico da contribuire")
                TextField("Commento", text: $contributeComment, axis: .vertical)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Commento da contribuire")
                Toggle(isOn: $consentCCBYSA) {
                    Text("Acconsento alla pubblicazione di dati e foto con licenza CC BY-SA / ODbL su \(scanResult?.catalog ?? "Open Food Facts"), con cessione irrevocabile delle foto come da termini OFF. Obbligatorio per inviare.")
                        .font(.footnote)
                }
                .accessibilityLabel("Consenso licenza CC BY-SA ODbL")
                .accessibilityHint("Obbligatorio per inviare il contributo")

                if contributeLoading {
                    ProgressView("Invio in corso...")
                        .accessibilityLabel("Invio contributo in corso")
                } else if let message = contributeSuccessMessage {
                    Label(message, systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                        .font(.subheadline)
                        .accessibilityLabel("Contributo inviato: \(message)")
                } else {
                    if let contributeError {
                        Text(contributeError.localizedDescription)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityLabel("Errore contributo: \(contributeError.localizedDescription)")
                    }
                    Button(contributeError == nil ? "Invia contributo" : "Riprova") {
                        Task { await sendContribute(code: barcode) }
                    }
                    .disabled(!consentCCBYSA || contributeLoading || isContributeEmpty)
                    .accessibilityHint("Disponibile solo dopo aver dato il consenso alla licenza")
                    if isContributeEmpty {
                        Text("Inserisci almeno un campo")
                            .font(.footnote)
                            .foregroundStyle(Color.textSecondary)
                    }
                }

                Divider()

                Text("Foto prodotto")
                    .font(.headline)
                    .accessibilityLabel("Foto prodotto")
                Text("Puoi aggiungere una foto JPEG, PNG o HEIC fino a 5 MB. Sarà pubblicata con licenza aperta CC BY-SA / ODbL con cessione irrevocabile come da termini OFF.")
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                PhotosPicker(
                    selection: $selectedPhotoItem,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Label(photoData == nil ? "Scegli una foto" : "Cambia foto", systemImage: "photo")
                }
                .accessibilityLabel("Scegli una foto del prodotto")
                .accessibilityHint("Apre la libreria foto")
                .onChange(of: selectedPhotoItem) {
                    Task { await loadSelectedPhoto(code: barcode) }
                }
                if photoData != nil {
                    Text(photoFilename)
                        .font(.footnote)
                        .foregroundStyle(Color.textSecondary)
                        .accessibilityLabel("Foto selezionata \(photoFilename)")
                }
                Picker("Tipo di foto", selection: $selectedImageField) {
                    Text("Fronte").tag("front_it")
                    Text("Ingredienti").tag("ingredients_it")
                    Text("Valori nutrizionali").tag("nutrition_it")
                    Text("Confezione").tag("packaging_it")
                }
                .accessibilityLabel("Tipo di foto")
                .accessibilityHint("Scegli quale vista del prodotto mostra la foto")

                if photoLoading {
                    ProgressView("Invio foto in corso...")
                        .accessibilityLabel("Invio foto in corso")
                } else if let message = photoSuccessMessage {
                    Label(message, systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                        .font(.subheadline)
                        .accessibilityLabel("Foto inviata: \(message)")
                } else {
                    if let photoError {
                        Text(photoError.localizedDescription)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityLabel("Errore foto: \(photoError.localizedDescription)")
                    }
                    Button(photoError == nil ? "Invia foto" : "Riprova") {
                        Task { await sendPhoto(code: barcode) }
                    }
                    .disabled(!consentCCBYSA || photoLoading || photoData == nil)
                    .accessibilityHint("Disponibile solo dopo aver dato il consenso e scelto una foto")
                    if photoData == nil {
                        Text("Scegli una foto per continuare")
                            .font(.footnote)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
        }
    }

    private func prefillContribute(from result: ScanResult?) {
        contributeName = name
        contributeBrands = brand
        if contributeQuantity.isEmpty { contributeQuantity = result?.packageQuantity ?? "" }
        if contributeCategories.isEmpty { contributeCategories = result?.categories.joined(separator: ", ") ?? "" }
        contributeSuccessMessage = nil
        contributeError = nil
        photoSuccessMessage = nil
        photoError = nil
    }

    private var isContributeEmpty: Bool {
        [contributeName, contributeBrands, contributeQuantity, contributeCategories, contributeLabels, contributeGenericName].allSatisfy {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// app_uuid stabile per installazione, riusando UserDefaults (come APIConfig)
    /// senza nuove dipendenze: generato una volta e riusato per ogni contribute().
    private static func persistedAppUUID() -> String {
        let key = "contributeAppUUID"
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString
        UserDefaults.standard.set(generated, forKey: key)
        return generated
    }

    private func sendContribute(code: String) async {
        contributeLoading = true
        contributeError = nil
        contributeSuccessMessage = nil
        do {
            let response = try await store.client.contribute(
                code: code,
                productName: contributeName.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                brands: contributeBrands.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                quantity: contributeQuantity.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                categories: contributeCategories.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                labels: contributeLabels.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                genericName: contributeGenericName.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                comment: contributeComment.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                appUUID: Self.persistedAppUUID(),
                consent: consentCCBYSA,
                productType: scanResult?.productType ?? scanResult?.source
            )
            contributeSuccessMessage = response.message ?? "Contributo inviato, grazie!"
        } catch {
            contributeError = error as? APIError ?? .transport(error)
        }
        contributeLoading = false
    }

    private func loadSelectedPhoto(code: String) async {
        guard let item = selectedPhotoItem else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
                photoData = nil
                photoError = .transport(URLError(.cannotDecodeContentData, userInfo: [NSLocalizedDescriptionKey: "Impossibile leggere la foto selezionata."]))
                return
            }
            photoData = data
            let (filename, _) = Self.photoFilenameAndMime(data: data, code: code, imagefield: selectedImageField)
            photoFilename = filename
            photoSuccessMessage = nil
            photoError = nil
        } catch {
            photoData = nil
            photoError = .transport(error)
        }
    }

    private func sendPhoto(code: String) async {
        guard let data = photoData else { return }
        // Ricalcola filename/mime dal contenuto: selectedImageField potrebbe
        // essere cambiato dopo la scelta della foto (filename stale).
        let (filename, mimeType) = Self.photoFilenameAndMime(data: data, code: code, imagefield: selectedImageField)
        photoFilename = filename
        photoLoading = true
        photoError = nil
        photoSuccessMessage = nil
        do {
            let response = try await store.client.uploadPhoto(
                code: code,
                imageData: data,
                filename: filename,
                mimeType: mimeType,
                imagefield: selectedImageField,
                consent: consentCCBYSA,
                productType: scanResult?.productType ?? scanResult?.source
            )
            photoSuccessMessage = response.message ?? "Foto inviata, grazie!"
        } catch {
            photoError = error as? APIError ?? .transport(error)
        }
        photoLoading = false
    }

    static let jpegMagic: [UInt8] = [0xFF, 0xD8, 0xFF]
    static let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    static func photoFilenameAndMime(data: Data, code: String, imagefield: String) -> (String, String) {
        if data.starts(with: jpegMagic) {
            return ("\(code)_\(imagefield).jpg", "image/jpeg")
        }
        if data.starts(with: pngMagic) {
            return ("\(code)_\(imagefield).png", "image/png")
        }
        return ("\(code)_\(imagefield).heic", "image/heic")
    }

    private func saveItem(another: Bool = false) async {
        guard !busy, !trimmed.isEmpty else { return }
        isSaving = true
        let cleanBrand = edits.brand
        if let scanResult {
            await store.addProduct(scanResult, name: trimmed, brand: cleanBrand,
                                   category: selectedCategory.nilIfEmpty, quantity: quantity,
                                   expiration: expirationDate, storage: location)
        } else {
            await store.addManual(name: trimmed, brand: cleanBrand, expirationDate: expirationDate,
                                  category: selectedCategory.nilIfEmpty, quantity: quantity,
                                  storageLocation: location)
        }
        isSaving = false
        if let error = store.error {
            errorMessage = error.localizedDescription
            showError = true
        } else {
            onSaved?(trimmed)
            guard another else { dismiss(); return }
            lastSaved = trimmed
            savedCount += 1
            name = ""
            brand = ""
            selectedCategory = ""
            location = nil
            expirationDate = nil
            quantity = 1
            scanResult = nil
            suggestions = []
            naming = true
        }
    }
}

extension InventoryStore {
    func addProduct(_ result: ScanResult, name: String, brand: String?, category: String?,
                    quantity: Int, expiration: Date? = nil, storage: String? = nil) async {
        await add(barcode: result.barcode, name: name, brand: brand, expirationDate: expiration,
                  category: category, imageURL: result.imageURL, quantity: quantity,
                  offTags: result.categories, storageLocation: storage, source: result.source,
                  productType: result.productType, pnnsGroup: result.pnnsGroup)
    }
}

private struct ProductBanner: View {
    let result: ScanResult?
    let name: String
    let category: String
    var lastSaved = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    private var heading: String {
        if !name.isEmpty { return name }
        if result != nil { return "Completa i dati" }
        return lastSaved.isEmpty ? "In dispensa" : "Prossimo prodotto"
    }

    private var subtitle: String {
        if let result {
            if result.provider == "local" { return "Dalla tua dispensa" }
            return result.packageQuantity?.nilIfEmpty ?? result.brand?.nilIfEmpty ?? "Codice acquisito"
        }
        if !category.isEmpty { return CategoryRegistry.displayName(for: category) }
        return name.isEmpty ? "Inizia dal nome del prodotto." : "Inserimento manuale"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    if let result {
                        Text(result.barcode).font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    if !lastSaved.isEmpty {
                        Label("In dispensa · \(lastSaved)", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold)).lineLimit(2)
                    }
                    Text(heading)
                        .font(.system(.title2, design: .serif, weight: .bold))
                        .lineLimit(3)
                    Text(subtitle).font(.subheadline)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                if typeSize <= .xxLarge {
                    if result?.imageURL != nil || !category.isEmpty {
                        CachedThumbnail(url: result?.imageURL.flatMap(URL.init(string:)), side: 82,
                                        contentMode: .fit, compartment: Compartment.inferCompartment(name: name, category: category),
                                        category: category)
                            .frame(width: 88, height: 88)
                            .background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
                    } else {
                        PantryArtwork.preserves.illustration.frame(width: 98, height: 78)
                    }
                }
            }
            if let result, result.found, result.provider != "local" {
                ProductFacts(result: result)
            }
        }
        .padding(16)
        .pantryHero()
    }
}

struct ProductFacts: View {
    let result: ScanResult
    @State private var showIngredients = false

    var body: some View {
        if result.nutriscoreGrade != nil || result.novaGroup != nil {
            HStack {
                if let grade = result.nutriscoreGrade {
                    Text("Nutri-Score \(grade)").padding(.horizontal, 11).padding(.vertical, 6)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                if let nova = result.novaGroup {
                    Text("NOVA \(nova)").padding(.horizontal, 11).padding(.vertical, 6)
                        .background(.white.opacity(0.14), in: Capsule())
                }
            }.font(.footnote.bold())
        }
        if let ingredients = result.ingredients?.nilIfEmpty {
            Button {
                showIngredients.toggle()
            } label: {
                HStack {
                    Text("Ingredienti")
                    Spacer()
                    Image(systemName: showIngredients ? "chevron.up" : "chevron.down")
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showIngredients ? "Espansi" : "Compressi")
            if showIngredients {
                VStack(alignment: .leading, spacing: 8) {
                    Text(ingredients).textSelection(.enabled)
                    Text("Verifica ingredienti e allergeni sulla confezione.").bold()
                }.font(.subheadline)
            }
        }
        if let url = result.catalogURL {
            Link(destination: url) {
                Label(result.catalog, systemImage: "arrow.up.right.square")
                    .font(.footnote.weight(.medium))
            }
            .buttonStyle(.borderless)
            .tint(.white)
        }
    }
}
