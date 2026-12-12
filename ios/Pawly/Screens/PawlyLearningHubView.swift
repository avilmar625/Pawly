import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyLearningHubView: View {
    @Environment(\.locale) private var locale
    @State private var refresh = 0
    @State private var articles: [PawlyNewsArticle] = []
    @State private var loading = false
    @State private var error: String?
    @State private var topic = "Actualidad"
    @State private var searchText = ""
    @AppStorage("pawly.learning.guidesExpanded") private var guidesExpanded = false
    private var matchingGuides: [Int] {
        guides.indices
            .filter { searchText.isEmpty || [guides[$0].0, guides[$0].1, guides[$0].3].map { PawlyLanguage.text(
                $0,
                language: locale.identifier
            ) }.joined(separator: " ").localizedCaseInsensitiveContains(searchText) }
    }
    private var matchingArticles: [PawlyNewsArticle] {
        articles
            .filter {
                searchText.isEmpty || $0.title.localizedCaseInsensitiveContains(searchText) || $0.source
                    .localizedCaseInsensitiveContains(searchText)
            }
    }
    private let topics = ["Actualidad", "Adopción", "Comportamiento", "Salud", "Perros", "Gatos"]
    private let guides: [(String, String, String, String)] = [
        (
            "Adopción responsable",
            "Antes y después de la llegada",
            "heart.fill",
            "Prepara un espacio tranquilo, acuerda responsabilidades, respeta los tiempos de adaptación y concierta una revisión veterinaria. Evita exigir contacto o paseos largos durante los primeros días."
        ),
        (
            "Comunicación animal",
            "Señales y lenguaje corporal",
            "eye.fill",
            "Observa postura, mirada, orejas, cola y distancia. Bostezos, lamidos de hocico o apartar la cabeza pueden indicar incomodidad. Permite que el animal se aleje y no fuerces interacciones."
        ),
        (
            "Paseos seguros",
            "Explorar con calma",
            "figure.walk",
            "Usa equipo bien ajustado, identificación y correa segura en zonas no valladas. Aumenta progresivamente duración y dificultad. En calor, prioriza horarios frescos, sombra y agua."
        ),
        (
            "Salud preventiva",
            "Rutinas que ayudan",
            "cross.case.fill",
            "Registra vacunas, desparasitación, medicación, peso y revisiones. Las pautas deben confirmarse con tu veterinario según especie, edad, entorno y antecedentes."
        ),
        (
            "Convivencia con niños",
            "Interacciones respetuosas",
            "figure.2.and.child.holdinghands",
            "Supervisa siempre. Enseña a no molestar mientras come, duerme o se refugia. Crea zonas de descanso seguras y deja que el animal inicie el contacto."
        )
    ]
    var body: some View {
        NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 17) {
            HStack {
                TextField("Buscar guías o noticias", text: $searchText).textFieldStyle(.roundedBorder)
                Menu {
                    ForEach(topics, id: \.self) { t in Button { topic = t } label: { if topic == t { Label(
                        LocalizedStringKey(t),
                        systemImage: "checkmark"
                    ) } else { Text(LocalizedStringKey(t)) } } }
                } label: { Label(LocalizedStringKey(topic), systemImage: "line.3.horizontal.decrease.circle") }
                    .buttonStyle(.bordered)
            }
            DisclosureGroup(isExpanded: $guidesExpanded) {
                ForEach(matchingGuides, id: \.self) { index in
                    let g = guides[index]
                    NavigationLink { PawlyGuideDetailView(title: g.0, subtitle: g.1, icon: g.2, content: g.3) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: g.2).font(.title2).foregroundStyle(PawlyColors.primary).frame(
                                width: 45,
                                height: 45
                            ).background(PawlyColors.mint, in: RoundedRectangle(cornerRadius: 14))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(LocalizedStringKey(g.0)).font(.headline).foregroundStyle(.primary)
                                Text(LocalizedStringKey(g.1)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }.padding(12).background(PawlyColors.canvas, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(.plain)
                }
                if matchingGuides
                    .isEmpty { Text("No hay guías que coincidan.").font(.caption).foregroundStyle(.secondary) }
            } label: { Text("Guías de Pawly").font(.title3.bold()).foregroundStyle(PawlyColors.ink) }
                .padding(13).background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 16))
            HStack {
                Text(locale.identifier == "ca" || locale.identifier == "eu" ? "Noticias en español" : "Noticias")
                    .font(.title3.bold())
                Spacer()
                Button("Actualizar") { refresh += 1 }.font(.caption.weight(.semibold))
            }
            if loading { ProgressView().frame(maxWidth: .infinity) }
            if let error { Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.secondary) }
            ForEach(matchingArticles) { a in
                Link(destination: a.url) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text(a.source).font(.caption).foregroundStyle(.secondary)
                    }.padding(13).frame(
                        maxWidth: .infinity,
                        alignment: .leading
                    ).background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }.padding(18) }.background(PawlyColors.canvas).navigationTitle("Aprender").task(id: [
            topic,
            locale.identifier,
            String(refresh)
        ]) { await loadNews() }}
    }
    @MainActor private func loadNews() async {
        let edition: (language: String, country: String, query: String)
        switch locale.identifier {
        case "en": edition = ("en", "US", "pets")
        case "fr": edition = ("fr", "FR", "animaux de compagnie")
        case "de": edition = ("de", "DE", "Haustiere")
        case "pt": edition = ("pt", "PT", "animais de estimação")
        default: edition = ("es", "ES", "mascotas")
        }
        var url = URLComponents(string: "https://news.google.com/rss/search")
        let term = topic == "Actualidad" ? edition.query : edition.query + " " + PawlyLanguage.text(
            topic,
            language: edition.language
        )
        url?.queryItems = [URLQueryItem(name: "q", value: term), URLQueryItem(name: "hl", value: edition.language),
                           URLQueryItem(name: "gl", value: edition.country), URLQueryItem(
                               name: "ceid",
                               value: edition.country + ":" + edition.language
                           )]
        guard let endpoint = url?.url else { return }
        loading = true
        error = nil
        defer { if !Task.isCancelled { loading = false } }
        do {
            let (data, response) = try await URLSession.shared.data(from: endpoint)
            guard !Task.isCancelled else { return }
            guard let http = response as? HTTPURLResponse,
                  (200 ..< 300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            articles = PawlyRSSParser.parse(data)
            if articles.isEmpty { error = "No hay noticias disponibles ahora." }
        } catch {
            if !Task.isCancelled { articles = []
                self.error = "No se han podido cargar las noticias. Comprueba la conexión."
            }
        }
    }
}

struct PawlyNewsArticle: Identifiable { let id: String
    let title: String
    let url: URL
    let source: String
}

final class PawlyRSSParser: NSObject, XMLParserDelegate {
    private var articles: [PawlyNewsArticle] = []
    private var current: [String: String] = [:]
    private var buffer = ""
    static func parse(_ data: Data) -> [PawlyNewsArticle] { let parser = XMLParser(data: data),
                                                                delegate = PawlyRSSParser()
        parser.delegate = delegate
        parser.parse()
        return delegate.articles
    }
    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) { if elementName == "item" { current = [:] }
        buffer = ""
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { buffer += string }
    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if ["title", "link", "source"]
            .contains(elementName) { current[elementName] = (current[elementName] ?? "") + buffer }
        if elementName == "item", let title = current["title"], let link = current["link"],
           let url = URL(string: link)
        { articles.append(PawlyNewsArticle(
            id: link,
            title: title,
            url: url,
            source: current["source"] ?? "Google News"
        )) }
        buffer = ""
    }
}
