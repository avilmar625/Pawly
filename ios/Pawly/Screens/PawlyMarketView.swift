import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

private struct PawlyMarketCategory: Identifiable {
    let id: String
    let detail: String
    let query: String
    let icon: String
}

struct PawlyMarketView: View {
    @State private var info = false
    @State private var search = ""
    @State private var category = "Todo"
    @State private var message: String?
    private let categories = [
        PawlyMarketCategory(
            id: "Pienso y alimentación",
            detail: "Nutrición diaria y dietas especiales",
            query: "pienso para perros",
            icon: "takeoutbag.and.cup.and.straw.fill"
        ),
        PawlyMarketCategory(
            id: "Comida húmeda",
            detail: "Texturas y formatos para cada etapa",
            query: "comida húmeda perros",
            icon: "fork.knife"
        ),
        PawlyMarketCategory(
            id: "Snacks y premios",
            detail: "Premios para entrenar y disfrutar",
            query: "snacks naturales perros",
            icon: "heart.fill"
        ),
        PawlyMarketCategory(
            id: "Juguetes y enriquecimiento",
            detail: "Olfato, masticación y juego",
            query: "juguetes enriquecimiento perros",
            icon: "tennisball.fill"
        ),
        PawlyMarketCategory(
            id: "Paseo y viaje",
            detail: "Arneses, correas y accesorios",
            query: "arneses correas perros",
            icon: "figure.walk"
        ),
        PawlyMarketCategory(
            id: "Higiene y cuidado",
            detail: "Champús, cepillos y limpieza",
            query: "higiene perros",
            icon: "drop.fill"
        ),
        PawlyMarketCategory(
            id: "Camas y descanso",
            detail: "Camas, mantas y transportines",
            query: "camas perros",
            icon: "bed.double.fill"
        )
    ]
    private var visible: [PawlyMarketCategory] {
        categories
            .filter {
                (category == "Todo" || $0.id == category) &&
                    (search.isEmpty || $0.id.localizedCaseInsensitiveContains(search) || $0.detail
                        .localizedCaseInsensitiveContains(search))
            }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        TextField("¿Qué estás buscando?", text: $search).textFieldStyle(.roundedBorder)
                            .submitLabel(.search)
                            .onSubmit { if !search.trimmingCharacters(in: .whitespaces).isEmpty { openSearch(search) } }
                        Menu {
                            Picker("Categoría", selection: $category) { ForEach(
                                ["Todo"] + categories.map(\.id),
                                id: \.self
                            ) { Text(LocalizedStringKey($0)).tag($0) } }
                        } label: {
                            Image(systemName: category == "Todo" ? "line.3.horizontal.decrease.circle" :
                                "line.3.horizontal.decrease.circle.fill")
                        }
                        .accessibilityLabel("Filtrar").accessibilityValue(Text(LocalizedStringKey(category)))
                        Button { openSearch(search) } label: { Image(systemName: "magnifyingglass") }
                            .accessibilityLabel("Buscar")
                            .disabled(search.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(visible) { item in
                        Button { openSearch(search.isEmpty ? item.query : search) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.icon).font(.title3).foregroundStyle(PawlyColors.primary).frame(
                                    width: 43,
                                    height: 43
                                ).background(PawlyColors.mint, in: RoundedRectangle(cornerRadius: 13))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.id).font(.headline).foregroundStyle(.primary)
                                    Text(item.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right").foregroundStyle(PawlyColors.primary)
                            }.padding(13)
                                .background(
                                    PawlyColors.surface,
                                    in: RoundedRectangle(cornerRadius: 16)
                                )
                        }.buttonStyle(.plain)
                    }
                    Text("Compara ingredientes, necesidades veterinarias y precio antes de comprar.").font(.caption)
                        .foregroundStyle(.secondary)
                    if let message { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary) }
                }.padding(18)
            }.background(PawlyColors.canvas).navigationTitle("Pawly Market").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button { info = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("Información")
                }
                .alert("Pawly Market", isPresented: $info) { Button("Cerrar") {} } message: {
                    Text("Encuentra productos en tiendas externas. Pawly no procesa pagos ni pedidos.")
                }
        }
    }
    private func openSearch(_ term: String) {
        var parts = URLComponents(string: "https://www.google.com/search")!
        parts.queryItems = [URLQueryItem(name: "tbm", value: "shop"), URLQueryItem(name: "q", value: term)]
        guard let url = parts.url else { message = "No se pudo preparar la búsqueda."
            return
        }
        UIApplication.shared.open(url)
    }
}
