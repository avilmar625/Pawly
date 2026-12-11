import SwiftUI

struct PawlyLegalLinks: View {
    private var base: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "PAWLY_BACKEND_URL") as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
    var body: some View {
        if let base {
            Link("legal.privacy", destination: base.appendingPathComponent("privacy"))
            Link("legal.terms", destination: base.appendingPathComponent("terms"))
        }
        if let contact = URL(string: "mailto:alexvilarrubla619@gmail.com") {
            Link("legal.contact", destination: contact)
        }
    }
}
