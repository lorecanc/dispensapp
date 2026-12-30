import SwiftUI

struct EmptyStateView<Actions: View>: View {
    var artwork: PantryArtwork?
    let title: String
    let message: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 12) {
            if let artwork {
                artwork.illustration
                    .frame(maxWidth: 196)
                    .background {
                        Circle().fill(Color.pantryMoss.opacity(0.085))
                    }
                    .padding(.bottom, 6)
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.largeTitle)
                    .foregroundStyle(Color.pantryMoss)
                    .accessibilityHidden(true)
            }

            Text(title)
                .font(.system(.title, design: .serif, weight: .bold))
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Text(message)
                .font(.body)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 12) {
                actions()
            }
            .padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 370)
        .padding(.horizontal, 12)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
    }
}
