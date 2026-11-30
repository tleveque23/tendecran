import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// Décodage et préparation des photos de profil (iOS et macOS, via Core Graphics)
enum AvatarPhoto {
    /// Côté de la photo enregistrée, en pixels
    static let outputSize = 512

    private static let cache = NSCache<NSData, CGImage>()

    /// Image décodée, gardée en cache pour ne pas décoder la photo à chaque rafraîchissement du minuteur
    static func image(from data: Data) -> CGImage? {
        let key = data as NSData
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = load(data, maxPixelSize: outputSize) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// Charge une photo de la bibliothèque, orientation appliquée, réduite pour le recadrage
    static func load(_ data: Data, maxPixelSize: Int = 2048) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Découpe le carré `rect` (en pixels de l'image) et l'enregistre en JPEG carré
    static func crop(_ image: CGImage, to rect: CGRect) -> Data? {
        let size = outputSize
        guard let context = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))

        // Core Graphics a l'origine en bas à gauche : on place l'image entière de sorte que `rect` remplisse le carré
        let scale = CGFloat(size) / rect.width
        let drawRect = CGRect(
            x: -rect.minX * scale,
            y: -(CGFloat(image.height) - rect.maxY) * scale,
            width: CGFloat(image.width) * scale,
            height: CGFloat(image.height) * scale
        )
        context.draw(image, in: drawRect)

        guard let output = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, output, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
