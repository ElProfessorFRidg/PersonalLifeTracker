import SwiftUI

struct CTContactsView: View {
    @State private var contacts: [CTContact] = []
    @State private var name: String = ""
    @State private var phone: String = ""
    @State private var role: String = "Responsable"
    @State private var employerID: UUID? = nil
    @State private var delay: Int = 10

    private static let store: JSONFileStore<[CTContact]> = JSONFileStore<[CTContact]>(fileName: "module_work_contacts.json")
    private let roles: [String] = ["Responsable", "Collègue", "RH", "Autre"]

    var body: some View {
        PLTScreen(title: "Contacts du taf") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    list
                    form(facts)
                }
            }
        }
        .onAppear { contacts = CTContactsView.store.load(defaultValue: []) }
    }

    @ViewBuilder
    private var list: some View {
        if contacts.isEmpty {
            PLTEmptyState(symbol: "phone", title: "Aucun contact", message: "Ajoute ton responsable ci-dessous pour l'appeler en un tap.")
        } else {
            Stepper("Si je suis en retard de \(delay) min", value: $delay, in: 5...120, step: 5)
            ForEach(contacts) { contact in
                card(contact)
            }
        }
    }

    private func card(_ c: CTContact) -> some View {
        let number: String = ContratDocs.dialable(c.phone)
        return PLTCard {
            HStack {
                VStack(alignment: .leading) {
                    Text(c.name).font(.headline)
                    CTNote(text: "\(c.role) · \(c.phone.isEmpty ? "pas de numéro" : c.phone)")
                }
                Spacer()
                CTDeleteButton(what: "ce contact") { remove(c.id) }
            }
            if !number.isEmpty {
                HStack(spacing: Theme.Spacing.m) {
                    if let url = URL(string: "tel:\(number)") {
                        Link("Appeler", destination: url).frame(minHeight: 44)
                    }
                    if let url = URL(string: "sms:\(number)") {
                        Link("Message", destination: url).frame(minHeight: 44)
                    }
                    if let url = lateURL(number) {
                        Link("Je suis en retard", destination: url).frame(minHeight: 44)
                    }
                }
            }
        }
    }

    /// Prépare le message : rien n'est envoyé sans que tu appuies sur envoyer.
    private func lateURL(_ number: String) -> URL? {
        let arrival: Date = Date().addingTimeInterval(TimeInterval(delay * 60))
        let text: String = ContratDocs.lateMessage(arrival: arrival, calendar: Calendar.current)
        let encoded: String = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "sms:\(number)&body=\(encoded)")
    }

    private func form(_ facts: AppFacts) -> some View {
        PLTCard {
            Text("Nouveau contact").font(.headline)
            TextField("Nom", text: $name).textFieldStyle(.roundedBorder)
            TextField("Téléphone", text: $phone).textFieldStyle(.roundedBorder).keyboardType(.phonePad)
            Picker("Rôle", selection: $role) {
                ForEach(roles, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            CTEmployerPicker(employers: facts.employers, selection: $employerID)
            Button("Ajouter") { add() }
                .buttonStyle(.pltPrimary)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func add() {
        contacts.append(CTContact(name: name, role: role, phone: phone, employerID: employerID))
        CTContactsView.store.save(contacts)
        name = ""
        phone = ""
    }

    private func remove(_ id: UUID) {
        contacts.removeAll { $0.id == id }
        CTContactsView.store.save(contacts)
    }
}
