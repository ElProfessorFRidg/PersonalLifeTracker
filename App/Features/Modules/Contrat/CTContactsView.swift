import SwiftUI

struct CTContactsView: View {
    @State private var contacts: [CTContact] = []
    @State private var isAdding: Bool = false
    @State private var name: String = ""
    @State private var phone: String = ""
    @State private var role: String = "Responsable"
    @State private var employerID: UUID? = nil
    @State private var delay: Int = 10
    @State private var toDelete: CTContact? = nil
    @State private var editedID: UUID? = nil
    @State private var isPicking: Bool = false

    static let store: JSONFileStore<[CTContact]> = JSONFileStore<[CTContact]>(fileName: "module_work_contacts.json")
    private let roles: [String] = ["Responsable", "Collègue", "RH", "Autre"]

    var body: some View {
        PLTScreen(title: "Contacts du taf") {
            if contacts.isEmpty {
                CTEmpty(symbol: "phone", title: "Aucun contact")
            } else {
                list
            }
            FactsReader { facts in
                form(facts)
                if contacts.isEmpty && !isAdding {
                    DOSuggestions(items: strangers.isEmpty ? Array(roles.prefix(3)) : Array(strangers.prefix(4))) { (item: String) in
                        formOpen(facts).wrappedValue = true
                        if roles.contains(item) { role = item } else { name = item; role = "Collègue" }
                    }
                }
            }
            if !contacts.isEmpty {
                lateCard
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .contactPicker(isPresented: $isPicking) { (picked: PLTPickedContact) in
            if !picked.name.isEmpty { name = picked.name }
            if !picked.phone.isEmpty { phone = picked.phone }
        }
        .onAppear { contacts = CTContactsView.store.load(defaultValue: []) }
        .confirmationDialog("Supprimer ce contact ?",
                            isPresented: Binding<Bool>(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let id = toDelete?.id { remove(id) }
                toDelete = nil
            }
            Button("Annuler", role: .cancel) { toDelete = nil }
        }
    }

    private var list: some View {
        PLTListGroup {
            ForEach(contacts) { contact in
                row(contact)
            }
        }
    }

    private func row(_ c: CTContact) -> some View {
        let number: String = ContratDocs.dialable(c.phone)
        return HStack(spacing: 0) {
            PLTRow(title: c.name, subtitle: c.phone.isEmpty ? c.role : "\(c.role) · \(c.phone)", showsSeparator: c.id != contacts.last?.id,
                   action: { edit(c) })
            if !number.isEmpty {
                iconLink("phone.fill", label: "Appeler \(c.name)", url: URL(string: "tel:\(number)"))
                iconLink("message.fill", label: "Écrire à \(c.name)", url: URL(string: "sms:\(number)"))
            }
            Button { toDelete = c } label: {
                Image(systemName: "trash").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Supprimer \(c.name)")
        }
    }

    @ViewBuilder
    private func iconLink(_ symbol: String, label: String, url: URL?) -> some View {
        if let url = url {
            Link(destination: url) {
                Image(systemName: symbol).frame(width: 44, height: 44)
            }
            .accessibilityLabel(label)
        }
    }

    private var lateCard: some View {
        PLTCard {
            Text("J'arrive dans").font(.headline)
            DOFlowLayout {
                ForEach(QuoDelayRules.choices(usual: nil), id: \.self) { (minutes: Int) in
                    DOPill(title: DonneesText.glued(Formatting.duration(minutes: minutes)), isOn: delay == minutes) { delay = minutes }
                }
            }
            ForEach(contacts) { c in
                if let url = ContratDocs.messageURL(phone: c.phone, text: lateText()) {
                    Link("Prévenir \(c.name)", destination: url)
                        .buttonStyle(.pltText)
                }
            }
            ShareLink(item: lateText()) {
                Label("Partager le message", systemImage: "square.and.arrow.up")
            }
        }
    }

    private func lateText() -> String {
        let arrival: Date = Date().addingTimeInterval(TimeInterval(delay * 60))
        return ContratDocs.lateMessage(arrival: arrival, calendar: Calendar.current)
    }

    /// Collègues déjà notés ailleurs dans l'app, sans contact pour l'instant.
    private var strangers: [String] {
        let names: [String] = EchStores.swaps.load(defaultValue: []).reversed().map { $0.person } + EchStores.team.load(defaultValue: []).map { $0.name }
        return names.filter { (n: String) -> Bool in !contacts.contains { FieldHints.isSame($0.name, n) } }
    }

    private func form(_ facts: AppFacts) -> some View {
        CTAddForm(editedID == nil ? "Ajouter un contact" : "Modifier le contact", isOpen: formOpen(facts)) {
            Button { isPicking = true } label: { Label("Choisir dans mes contacts", systemImage: "person.crop.circle.badge.plus") }
                .buttonStyle(.pltSecondary)
            PLTTextField("Nom", text: $name).textFieldStyle(.plt)
            if editedID == nil { PLTHints(text: $name, known: strangers) }
            PLTTextField("Téléphone", text: $phone).textFieldStyle(.plt).keyboardType(.phonePad)
            DOFlowLayout {
                ForEach(roles, id: \.self) { (r: String) in DOPill(title: r, isOn: role == r) { role = r } }
            }
            if !facts.employers.isEmpty {
                CTEmployerPicker(employers: facts.employers, selection: $employerID)
            }
            Button(editedID == nil ? "Ajouter" : "Enregistrer") { add() }
                .buttonStyle(.pltPrimary)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    /// À l'ouverture d'un nouveau contact : champs vides, seul employeur déjà choisi. À la fermeture : plus de modification en cours.
    private func formOpen(_ facts: AppFacts) -> Binding<Bool> {
        return Binding<Bool>(get: { isAdding }, set: { (open: Bool) in
            if open {
                employerID = facts.employers.count == 1 ? facts.employers.first?.id : nil
            } else {
                clear()
            }
            isAdding = open
        })
    }

    private func clear() {
        editedID = nil
        name = ""
        phone = ""
        role = "Responsable"
    }

    private func edit(_ c: CTContact) {
        editedID = c.id
        name = c.name
        phone = c.phone
        role = c.role
        employerID = c.employerID
        isAdding = true
    }

    private func add() {
        let clean: String = name.trimmingCharacters(in: .whitespaces)
        if let id = editedID, let index = contacts.firstIndex(where: { $0.id == id }) {
            contacts[index].name = clean
            contacts[index].role = role
            contacts[index].phone = phone
            contacts[index].employerID = employerID
        } else {
            contacts.append(CTContact(name: clean, role: role, phone: phone, employerID: employerID))
        }
        CTContactsView.store.save(contacts)
        clear()
        isAdding = false
    }

    private func remove(_ id: UUID) {
        if editedID == id {
            clear()
            isAdding = false
        }
        contacts.removeAll { $0.id == id }
        CTContactsView.store.save(contacts)
    }
}
