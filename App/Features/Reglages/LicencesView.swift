import SwiftUI

/// Les licences des dessins repris dans l'app, en entier.
struct LicencesView: View {
    @Environment(\.palette) private var palette

    /// Un paragraphe par ligne d'écran : un seul long texte se dessine lentement.
    private static let paragraphs: [String] = {
        guard let url = Bundle.main.url(forResource: "licences_icones", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n\n").map { (p: String) -> String in
            return p.split(separator: "\n").map { (l: Substring) -> String in return l.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        }.filter { (p: String) -> Bool in return !p.isEmpty }
    }()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ForEach(Array(LicencesView.paragraphs.enumerated()), id: \.offset) { (item: (offset: Int, element: String)) in
                    Text(item.element)
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(Theme.Spacing.m)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}
