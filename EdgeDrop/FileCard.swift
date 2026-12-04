import SwiftUI
import ImageIO

/// Kartica fajla koja "leti" između ekrana. Ista je na iPhoneu i na Macu.
struct FileCard: View {
    let name: String
    let image: Image?

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if let image {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(name)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
    }
}

/// Mala sličica iz podataka slike (radi i na iOS-u i na macOS-u).
/// Vraća nil ako fajl nije slika.
func previewImage(from data: Data, maxPixelSize: Int = 600) -> Image? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return Image(decorative: cgImage, scale: 1)
}
