import SwiftUI

// MARK: - PantryTone

/// Tono visivo delle sezioni dispensa, mappato sui token palette esistenti.
enum PantryTone: CaseIterable {
    case ok
    case soon
    case expired
    case neutral

    /// Accento pieno del tono; fill/bordi derivano da questo con opacity.
    var accent: Color {
        switch self {
        case .ok: .statusFresh
        case .soon: .statusSoon
        case .expired: .statusExpired
        case .neutral: .pantryMoss
        }
    }

    /// Nome parlato per l'accessibilityLabel.
    var accessibilityName: String {
        switch self {
        case .ok: "freschi"
        case .soon: "in scadenza"
        case .expired: "scaduti"
        case .neutral: "neutri"
        }
    }
}

// MARK: - PantryDisclosureGroup

/// Mantiene le righe allo stesso livello nella List, senza rientri annidati.
struct PantryDisclosureGroup<Content: View>: View {
    let title: String
    let icon: String
    let count: Int
    let tone: PantryTone
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(tone.accent)
                    .frame(width: 24)
                Text(title)
                    .foregroundStyle(Color.textPrimary)
                Spacer(minLength: 0)
                Text("\(count)")
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .foregroundStyle(Color.textSecondary)
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 18))
        .listRowBackground(Color.surface.overlay(tone.accent.opacity(0.10)))
        .listRowSeparator(.hidden)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel("\(title), \(count) prodotti" + (tone == .neutral ? "" : ", \(tone.accessibilityName)"))
        .accessibilityValue(isExpanded ? "Espanso" : "Compresso")

        if isExpanded { content() }
    }
}
