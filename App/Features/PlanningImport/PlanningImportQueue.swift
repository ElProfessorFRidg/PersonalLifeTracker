import PDFKit
import PhotosUI
import SwiftUI
import UIKit

/// Ce qui reste à lire quand tu importes plusieurs photos ou pages d'un coup.
enum PlanningImportSource {
    case photo(PhotosPickerItem)
    case image(UIImage)

    func load() async -> UIImage? {
        switch self {
        case .image(let image):
            return image
        case .photo(let item):
            guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
            return UIImage(data: data)
        }
    }
}

enum PlanningImportQueue {
    static let limit: Int = 10

    /// Images d'un fichier : la photo elle-même, ou les pages d'un PDF.
    static func images(from data: Data) -> [UIImage] {
        if let image = UIImage(data: data) { return [image] }
        guard let document = PDFDocument(data: data) else { return [] }
        var pages: [UIImage] = []
        for index in 0..<min(document.pageCount, limit) {
            guard let page = document.page(at: index) else { continue }
            let bounds: CGRect = page.bounds(for: .cropBox)
            let longest: CGFloat = max(bounds.width, bounds.height)
            if longest <= 0 { continue }
            let scale: CGFloat = 2600 / longest
            // La vignette applique déjà la rotation de la page.
            let isTurned: Bool = page.rotation % 180 != 0
            let size: CGSize = isTurned
                ? CGSize(width: bounds.height * scale, height: bounds.width * scale)
                : CGSize(width: bounds.width * scale, height: bounds.height * scale)
            pages.append(page.thumbnail(of: size, for: .cropBox))
        }
        return pages
    }
}
