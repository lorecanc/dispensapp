import SwiftUI

struct ContentView: View {
    @Environment(InventoryStore.self) private var inventory
    @State private var shopping = ShoppingStore()

    var body: some View {
        tabContent
            .tint(Color.pantryMoss)
            .environment(shopping)
            .onChange(of: inventory.selectedPantryId) {
                // Le richieste ancora in volo restano legate alla vecchia dispensa.
                shopping = ShoppingStore()
            }
    }

    @ViewBuilder
    private var tabContent: some View {
        if #available(iOS 26.0, *) {
            TabView {
                Tab("Dispensa", systemImage: "refrigerator") {
                    NavigationStack {
                        InventoryListView()
                    }
                }
                Tab("Spesa", systemImage: "cart") {
                    NavigationStack {
                        ShoppingListView().id(ObjectIdentifier(shopping))
                    }
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tabBarMinimizeBehavior(.onScrollDown)
        } else if #available(iOS 18.0, *) {
            TabView {
                Tab("Dispensa", systemImage: "refrigerator") {
                    NavigationStack {
                        InventoryListView()
                    }
                }
                Tab("Spesa", systemImage: "cart") {
                    NavigationStack {
                        ShoppingListView().id(ObjectIdentifier(shopping))
                    }
                }
            }
            .tabViewStyle(.sidebarAdaptable)
        } else {
            TabView {
                NavigationStack {
                    InventoryListView()
                }
                .tabItem {
                    Label("Dispensa", systemImage: "refrigerator")
                }

                NavigationStack {
                    ShoppingListView().id(ObjectIdentifier(shopping))
                }
                .tabItem {
                    Label("Spesa", systemImage: "cart")
                }
            }
        }
    }
}
