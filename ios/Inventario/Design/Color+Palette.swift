import SwiftUI

// Colori adattivi dal catalogo, condivisi tra dispensa, spesa e moduli.
extension Color {
    // Raw palette — 1:1 with Assets.xcassets Color Sets
    static let pantryMoss = Color("PantryMoss")
    static let pantryTerracotta = Color("PantryTerracotta")
    static let pantryCream = Color("PantryCream")
    static let pantryLinen = Color("PantryLinen")
    static let pantryEspresso = Color("PantryEspresso")
    static let pantryStone = Color("PantryStone")
    static let pantryOat = Color("PantryOat")
    static let statusFresh = Color("StatusFresh")
    static let statusSoon = Color("StatusSoon")
    static let statusExpired = Color("StatusExpired")

    // Semantic tokens — stable aliases for app code
    /// Page / screen background (cream in light, near-black in dark).
    static let appBackground = Color("PantryCream")
    /// Surface for cards, sheets content, list rows (white / dark gray).
    static let surface = Color("PantryLinen")
    /// Secondary surface / section background, separators (oat).
    static let surfaceSecondary = Color("PantryOat")
    /// Primary text (deep green / light cream).
    static let textPrimary = Color("PantryEspresso")
    /// Secondary text / captions (stone).
    static let textSecondary = Color("PantryStone")
    /// Primary accent for CTAs, selection, active states (moss).
    static let accentTerra = Color("PantryMoss")
    /// Secondary accent for highlights, badges (terracotta).
    static let accentTerraSecondary = Color("PantryTerracotta")
    /// Subtle border / divider derived from stone with opacity.
    static var borderTerra: Color { Color.pantryStone.opacity(0.25) }
}
