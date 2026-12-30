import SwiftUI

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

struct ManualEntryView: View {
    var initialName = ""
    var initialCategory = ""
    var initialBarcode = ""

    var body: some View {
        ScanPreviewSheet(initialName: initialName, initialCategory: initialCategory, initialBarcode: initialBarcode)
    }
}

/// A nil location follows the selected category until the user overrides it.
struct ProductStorage: View {
    @Binding var category: String
    @Binding var location: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    private var suggested: String { CategoryRegistry.storageLocation(for: category) }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 7))
        VStack(spacing: 13) {
            CategoryPicker(selection: $category)
                .frame(minHeight: 40)
            layout {
                ForEach(CategoryRegistry.storageCodes, id: \.self) { code in
                    let selected = code == (location ?? suggested)
                    Button {
                        location = code
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: CategoryRegistry.storageIcon(for: code) ?? "archivebox")
                                .font(.title3)
                            Text(CategoryRegistry.storageLabel(for: code))
                                .font(.footnote.weight(.semibold))
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .padding(.vertical, 4)
                        .foregroundStyle(selected ? Color.pantryLinen : Color.pantryMoss)
                        .background(Color.pantryMoss.opacity(selected ? 1 : 0.08), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if location != nil {
                Button("Segui la categoria · \(CategoryRegistry.storageLabel(for: suggested))") {
                    location = nil
                }
                .font(.footnote.weight(.medium))
                .buttonStyle(.borderless)
            }
        }
        .padding(.bottom, 6)
    }
}

struct ExpiryPicker: View {
    @Binding var date: Date?
    let estimated: Bool
    var category = ""
    @State private var choosing = false
    @State private var draft = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                draft = date ?? Date.now
                choosing = true
            } label: {
                HStack {
                    Text("Scadenza").foregroundStyle(Color.textPrimary)
                    Spacer()
                    Label(date?.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "it_IT"))) ?? "Scegli data",
                          systemImage: date == nil ? "calendar.badge.plus" : "calendar")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.pantryMoss)
            .sheet(isPresented: $choosing) {
                NavigationStack {
                    ScrollView {
                        DatePicker("Scadenza", selection: $draft, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .environment(\.locale, Locale(identifier: "it_IT"))
                            .padding()
                    }
                    .navigationTitle("Data sulla confezione")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Annulla") { choosing = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Conferma") { date = draft; choosing = false }
                        }
                    }
                }
                .presentationDetents([.height(475), .large])
                .tint(Color.pantryMoss)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([0, 1, 3, 7], id: \.self) { days in
                        shortcut(days: days)
                    }
                }
            }
            if date != nil {
                Button("Rimuovi data") { date = nil }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
            } else {
                if estimated, let preview = CategoryRegistry.estimatedExpiry(for: category) {
                    Label("Stima per la categoria · \(preview.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "it_IT"))))",
                          systemImage: "calendar.badge.clock")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.pantryMoss)
                }
                Text(estimated ? "Senza data useremo una stima. Verifica la confezione." : "Senza categoria e data non verrà indicata una scadenza.")
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func shortcut(days: Int) -> some View {
        let calendar = Calendar.current
        let target = calendar.date(byAdding: .day, value: days, to: .now) ?? .now
        let selected = date.map { calendar.isDate($0, inSameDayAs: target) } ?? false
        let text = days == 0 ? "Oggi" : days == 1 ? "Domani" : "+\(days) g"
        return Button {
            date = target
        } label: {
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? Color.surface : Color.pantryMoss)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.pantryMoss.opacity(selected ? 1 : 0.1), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(days > 1 ? "Tra \(days) giorni" : text)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
