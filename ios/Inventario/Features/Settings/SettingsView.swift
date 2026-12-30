import SwiftUI

struct SettingsView: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var apiURL: String = APIConfig.baseURLString
    @State private var connectionStatus: ConnectionStatus?
    @State private var editingServer = false
    @State private var activeURL = APIConfig.baseURLString
    @State private var confirmServer = false
    private var draft: String { apiURL.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—" }

    enum ConnectionStatus: Equatable {
        case testing
        case success(Int, Int, Bool)
        case failure(String)

        var color: Color {
            switch self {
            case .testing: return Color.pantryStone
            case .success: return Color.statusFresh
            case .failure: return Color.statusExpired
            }
        }

        var icon: String {
            switch self {
            case .testing: return "hourglass"
            case .success: return "checkmark.circle.fill"
            case .failure: return "xmark.circle.fill"
            }
        }

        var label: String {
            switch self {
            case .testing: return "Verifica in corso..."
            case .success(let categories, let departments, let ready):
                let result = ready ? "Database connesso" : "Database non verificabile"
                return "\(result) · \(categories) categorie · \(departments) reparti"
            case .failure(let msg): return msg
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Connessione", systemImage: "network")
                            .font(.system(.title2, design: .serif, weight: .bold))
                        Text(APIConfig.validatedBase(activeURL)?.host ?? "Indirizzo non valido")
                            .font(.subheadline.monospaced())
                            .foregroundStyle(Color.textSecondary)
                        if let status = connectionStatus {
                            Label(status.label, systemImage: status.icon)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(status.color)
                        }
                        Button {
                            Task { await testConnection() }
                        } label: {
                            if connectionStatus == .testing {
                                ProgressView()
                            } else {
                                Label(draft == activeURL ? "Verifica connessione" : "Verifica nuovo server",
                                      systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        .buttonStyle(PantryActionStyle(secondary: true))
                        .disabled(connectionStatus == .testing || APIConfig.validatedBase(draft) == nil)
                    }.padding(.vertical, 8)
                    DisclosureGroup("Indirizzo del server", isExpanded: $editingServer) {
                        TextField("URL API", text: $apiURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: apiURL) { _, _ in connectionStatus = nil }
                        if APIConfig.validatedBase(draft) == nil {
                            Text("Inserisci un indirizzo HTTP o HTTPS completo.").foregroundStyle(Color.statusExpired)
                                .font(.footnote)
                        }
                        if draft != APIConfig.production {
                            Button("Ripristina indirizzo di produzione") { apiURL = APIConfig.production }
                        }
                        if draft != activeURL {
                            Button("Usa questo server") { confirmServer = true }
                                .disabled(APIConfig.validatedBase(draft) == nil || connectionStatus == .testing)
                            Button("Annulla modifica") { apiURL = activeURL }
                        }
                    }
                } footer: {
                    if draft != activeURL {
                        Text("L’indirizzo è in prova. La verifica non invia il token della dispensa.")
                    }
                }

                Section("Esportazione") {
                    ShareLink(
                        item: store.exportedMarkdown ?? "Nessun dato disponibile.",
                        subject: Text("Dispensa"),
                        message: Text("Ecco l'elenco dei prodotti in dispensa.")
                    ) {
                        Label("Condividi dispensa", systemImage: "square.and.arrow.up")
                    }
                    .disabled(store.exportedMarkdown == nil)

                    Button {
                        Task { await store.exportMarkdown() }
                    } label: {
                        HStack {
                            Label("Genera esportazione", systemImage: "doc.badge.plus")
                            Spacer()
                            if store.exportedMarkdown != nil {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.statusFresh)
                            }
                        }
                    }
                    .accessibilityLabel("Genera esportazione markdown")
                    .accessibilityHint("Crea il file markdown della dispensa per la condivisione")
                }

                Section("Informazioni") {
                    HStack {
                        Label("Versione", systemImage: "info.circle")
                        Spacer()
                        Text(version)
                            .foregroundStyle(Color.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Versione \(version)")
                }
            }
            .pantryForm()
            .navigationTitle("Impostazioni")
            .alert("Cambiare server?", isPresented: $confirmServer) {
                Button("Annulla", role: .cancel) {}
                Button("Usa server") {
                    APIConfig.baseURLString = draft
                    activeURL = draft
                    editingServer = false
                }
            } message: {
                Text("Le prossime richieste, con il token e i dati della dispensa, verranno inviate a \(draft). Usa solo un server di fiducia.")
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fatto") { dismiss() }
                }
            }
        }
    }

    private func testConnection() async {
        let target = draft
        guard let url = APIConfig.validatedBase(target), connectionStatus != .testing else { return }
        connectionStatus = .testing
        do {
            let result = try await store.client.checkServer(url)
            guard draft == target else { return }
            connectionStatus = .success(result.categories, result.departments, result.database)
        } catch {
            guard draft == target else { return }
            connectionStatus = .failure("Verifica non riuscita. Controlla l’indirizzo e la rete.")
        }
    }
}
