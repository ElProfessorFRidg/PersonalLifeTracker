import ContactsUI
import SwiftUI

/// Un contact choisi dans la liste du téléphone. iOS ne donne à l'app que celui-là : aucune autorisation à demander.
struct PLTPickedContact: Equatable {
    let name: String
    let phone: String
}

extension View {
    func contactPicker(isPresented: Binding<Bool>, onPick: @escaping (PLTPickedContact) -> Void) -> some View {
        return background { ContactPickerHost(isPresented: isPresented, onPick: onPick).frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

/// Le choix d'iOS se présente lui-même : posé dans une feuille SwiftUI, il s'affiche vide.
private struct ContactPickerHost: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onPick: (PLTPickedContact) -> Void

    func makeCoordinator() -> Coordinator { return Coordinator(self) }

    func makeUIViewController(context: Context) -> UIViewController { return UIViewController() }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        context.coordinator.host = self
        guard isPresented, controller.presentedViewController == nil else { return }
        let picker: CNContactPickerViewController = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        // Un seul numéro : la fiche se prend d'un toucher. Plusieurs : on choisit lequel.
        picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count <= 1")
        DispatchQueue.main.async {
            if controller.viewIfLoaded?.window != nil { controller.present(picker, animated: true) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, CNContactPickerDelegate {
        var host: ContactPickerHost

        init(_ host: ContactPickerHost) { self.host = host }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            finish(contact, phone: contact.phoneNumbers.first?.value.stringValue ?? "")
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
            finish(contactProperty.contact, phone: (contactProperty.value as? CNPhoneNumber)?.stringValue ?? "")
        }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { host.isPresented = false }

        private func finish(_ contact: CNContact, phone: String) {
            let name: String = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.organizationName
            host.onPick(PLTPickedContact(name: name, phone: phone))
            host.isPresented = false
        }
    }
}
