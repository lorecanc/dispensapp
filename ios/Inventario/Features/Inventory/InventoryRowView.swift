import SwiftUI

struct QuantityBadge: View {
    let quantity: Int

    var body: some View {
        Text("×\(quantity)")
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.pantryOat.opacity(0.6), in: Capsule())
            .accessibilityLabel("Quantità \(quantity)")
    }
}

struct InventoryRowView: View {
    let item: InventoryItem
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                CachedThumbnail(
                    url: item.imageURL.flatMap(URL.init(string:)), side: 52,
                    cornerRadius: 15,
                    compartment: item.compartment, category: item.category
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let brand = item.brand, !brand.isEmpty {
                    Text(brand)
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        expiration
                        storage
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        expiration
                        storage
                    }
                }
                .font(.caption.weight(.medium))

                if typeSize.isAccessibilitySize {
                    QuantityBadge(quantity: item.quantity)
                }
            }
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize {
                QuantityBadge(quantity: item.quantity)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Tocca per dettagli, scorri a sinistra per eliminare, a destra per segnare consumato")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var expiration: some View {
        let status = ItemStatus.from(statusString: item.status)
        if let label = item.expiryText() {
            HStack(spacing: 4) {
                Image(systemName: status == .ok ? "calendar" : status.symbol)
                Text(label)
            }
            .fontWeight(.semibold)
            .foregroundStyle(status == .ok ? Color.textSecondary : status.color)
        } else if status != .ok {
            StatusBadge(status: status)
        }
    }

    private var storage: some View {
        HStack(spacing: 4) {
            if let icon = CategoryRegistry.storageIcon(for: storageLocationCode) {
                Image(systemName: icon)
            }
            Text(storageLabel)
        }
        .foregroundStyle(Color.textSecondary)
    }

    private var accessibilityLabel: String {
        var parts: [String] = [item.name]
        if let brand = item.brand, !brand.isEmpty { parts.append(brand) }
        if let category = item.category { parts.append(CategoryRegistry.displayName(for: category)) }
        if let source = productSource { parts.append("Tipo: \(source.displayName)") }
        parts.append("Conservazione: \(storageLabel)")
        let status = ItemStatus.from(statusString: item.status)
        parts.append(status.label)
        parts.append("quantità \(item.quantity)")
        if let date = item.fullExpiryDate {
            if item.isEstimated { parts.append("Data stimata") }
            parts.append("scadenza \(date)")
        }
        return parts.joined(separator: ", ")
    }

    private var storageLocationCode: String {
        item.storageCode
    }

    private var storageLabel: String {
        CategoryRegistry.storageLabel(for: storageLocationCode)
    }

    private var productSource: ProductSource? {
        (item.source ?? item.productType).flatMap(ProductSource.init)
    }
}
