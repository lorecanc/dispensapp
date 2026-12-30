import SwiftUI

struct StatusBadge: View {
    let status: ItemStatus

    var body: some View {
        Label(status.label, systemImage: status.symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(status.color.opacity(0.10), in: Capsule())
            .accessibilityLabel("Stato \(status.label)")
            .accessibilityHint(status == .ok ? "Prodotto fresco" : status == .expiringSoon ? "Prodotto in scadenza a breve" : "Prodotto scaduto")
            .accessibilityAddTraits(.isStaticText)
            .dynamicTypeSize(.xSmall ... .accessibility2)
    }
}
