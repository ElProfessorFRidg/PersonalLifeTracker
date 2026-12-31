import PhotosUI
import SwiftUI

/// Une image à lire : la capture de l'appli du magasin, par exemple.
struct CodePhotoButton: View {
    let isBusy: Bool
    let onImages: ([UIImage]) -> Void
    @State private var picked: PhotosPickerItem? = nil

    var body: some View {
        PhotosPicker(selection: $picked, matching: .images) { Label("Depuis une photo", systemImage: "photo") }
            .buttonStyle(.pltSecondary)
            .disabled(isBusy)
            .overlay { if isBusy { ProgressView() } }
            .onChange(of: picked) { (_: PhotosPickerItem?, item: PhotosPickerItem?) in
                guard let item = item else { return }
                picked = nil
                Task { @MainActor in
                    if let image = await PlanningImportSource.photo(item).load() { onImages([image]) }
                }
            }
    }
}
