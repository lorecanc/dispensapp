import SwiftUI

enum PantryArtwork: String {
    case preserves = "Preserves"
    case basket = "MarketBasket"

    var illustration: some View {
        Image(rawValue)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

/// Riepilogo della lista attiva. Le azioni e i conteggi restano nelle viste chiamanti.
struct PantryHeader: View {
    let artwork: PantryArtwork
    let title: String
    let summary: String
    var progress: Double? = nil
    let add: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    private let ink = Color(red: 0.075, green: 0.25, blue: 0.20)
    private let paper = Color(red: 1, green: 0.97, blue: 0.87)

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(.largeTitle, design: .serif, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(summary)
                    .font(.subheadline.weight(.medium))
                    .contentTransition(.numericText())
                if let progress {
                    ProgressView(value: progress)
                        .tint(paper)
                        .frame(maxWidth: 130)
                        .padding(.top, 2)
                        .accessibilityHidden(true)
                }
                Button(action: add) {
                    Label("Aggiungi", systemImage: "plus")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .foregroundStyle(ink)
                        .background(paper, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Aggiungi prodotto")
                .padding(.top, 6)
            }
            .foregroundStyle(paper)
            .layoutPriority(1)
            Spacer(minLength: 4)
            if typeSize <= .xLarge {
                artwork.illustration
                    .frame(maxWidth: 178, maxHeight: 130)
            }
        }
        .padding(.leading, 22)
        .padding(.trailing, 10)
        .padding(.vertical, 13)
        .background {
            LinearGradient(colors: [ink, Color(red: 0.13, green: 0.39, blue: 0.30)],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
                .overlay(alignment: .trailing) {
                    Circle().fill(.white.opacity(0.055)).scaleEffect(1.42)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

struct PantryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var secondary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(secondary ? Color.pantryMoss : Color.pantryLinen)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.pantryMoss.opacity(secondary ? 0.10 : 1), in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.5)
            .contentShape(Capsule())
    }
}

/// I filtri restano scorrevoli anche con caratteri di dimensioni accessibili.
struct ListScopeButton: View {
    let title: String
    let count: Int
    var tint: Color = .pantryMoss
    var showCount = true
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                if showCount {
                    Text("\(count)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .font(.caption.bold())
                        .foregroundStyle(selected ? Color.pantryLinen : tint)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 21)
                        .background(selected ? Color.pantryLinen.opacity(0.20) : tint.opacity(0.12), in: Capsule())
                }
            }
            .fixedSize()
            .frame(minHeight: 21)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected ? Color.pantryLinen : Color.textPrimary)
            .padding(.leading, 10)
            .padding(.trailing, showCount ? 6 : 10)
            .padding(.vertical, 8)
            .background(selected ? tint : Color.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Color.clear : Color.pantryOat))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    func pantryHero() -> some View {
        foregroundStyle(Color(red: 1, green: 0.97, blue: 0.88))
            .background(LinearGradient(colors: [Color(red: 0.075, green: 0.25, blue: 0.20),
                                                Color(red: 0.13, green: 0.39, blue: 0.30)],
                                       startPoint: .bottomLeading, endPoint: .topTrailing),
                        in: RoundedRectangle(cornerRadius: 23, style: .continuous))
    }

    func pantryForm() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.appBackground)
            .tint(Color.pantryMoss)
    }

    func pantryListInset() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
