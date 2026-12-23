import PhotosUI
import SwiftUI
import UIKit

/// Une photo, un scan ou un fichier (image ou PDF), en une rangée de boutons.
struct ImageSourceButtons: View {
    let isBusy: Bool
    let onImages: ([UIImage]) -> Void

    @State private var picked: [PhotosPickerItem] = []
    @State private var showsFiles: Bool = false
    @State private var showsScanner: Bool = false

    private var canScan: Bool {
        let purpose: String = Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String ?? ""
        return DocumentScannerView.isAvailable && !purpose.isEmpty
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if canScan {
                Button { showsScanner = true } label: { Label("Scanner", systemImage: "doc.viewfinder") }
            }
            PhotosPicker(selection: $picked, maxSelectionCount: 2, matching: .images) {
                Label("Photo", systemImage: "photo")
            }
            Button { showsFiles = true } label: { Label("Fichier", systemImage: "folder") }
        }
        .buttonStyle(.pltSecondary)
        .disabled(isBusy)
        .overlay { if isBusy { ProgressView() } }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.image, .pdf]) { (result: Result<URL, Error>) in
            guard case .success(let url) = result else { return }
            let isScoped: Bool = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            onImages((try? Data(contentsOf: url)).map { PlanningImportQueue.images(from: $0) } ?? [])
        }
        .fullScreenCover(isPresented: $showsScanner) {
            DocumentScannerView { (pages: [UIImage]) in
                showsScanner = false
                onImages(pages)
            } onCancel: {
                showsScanner = false
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { (_: [PhotosPickerItem], items: [PhotosPickerItem]) in
            if items.isEmpty { return }
            picked = []
            Task { @MainActor in
                var images: [UIImage] = []
                for item in items {
                    if let image = await PlanningImportSource.photo(item).load() { images.append(image) }
                }
                onImages(images)
            }
        }
    }
}
