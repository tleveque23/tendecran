import SwiftUI

/// Recadrage d'une photo dans un rond : glisser pour déplacer, pincer ou utiliser le curseur pour zoomer
struct PhotoCropView: View {
    @Environment(\.dismiss) private var dismiss

    let image: CGImage
    let onCrop: (Data) -> Void

    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var dragTranslation: CGSize = .zero
    @GestureState private var pinchScale: CGFloat = 1

    private let side: CGFloat = 300
    private let maxZoom: CGFloat = 5

    private var pixelSize: CGSize { CGSize(width: image.width, height: image.height) }

    /// Points par pixel pour que le petit côté de l'image remplisse le rond au zoom 1
    private var baseScale: CGFloat { side / min(pixelSize.width, pixelSize.height) }

    private var liveZoom: CGFloat { min(max(zoom * pinchScale, 1), maxZoom) }

    private var liveOffset: CGSize {
        clamped(CGSize(width: offset.width + dragTranslation.width, height: offset.height + dragTranslation.height), zoom: liveZoom)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Text("Déplace et agrandis ta photo pour qu'elle remplisse le rond.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                cropArea

                HStack(spacing: 12) {
                    Image(systemName: "minus.magnifyingglass")
                    Slider(value: $zoom, in: 1...maxZoom)
                        .onChange(of: zoom) { offset = clamped(offset, zoom: zoom) }
                        .accessibilityLabel("Zoom")
                    Image(systemName: "plus.magnifyingglass")
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: side)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Recadrer la photo")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Choisir", action: crop)
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
#endif
    }

    private var cropArea: some View {
        let scale = baseScale * liveZoom
        return Image(decorative: image, scale: 1)
            .resizable()
            .frame(width: pixelSize.width * scale, height: pixelSize.height * scale)
            .offset(liveOffset)
            .frame(width: side, height: side)
            .clipped()
            .overlay {
                // Assombrit ce qui restera hors du rond
                Rectangle()
                    .fill(.black.opacity(0.55))
                    .mask {
                        Rectangle()
                            .overlay { Circle().blendMode(.destinationOut) }
                            .compositingGroup()
                    }
                    .allowsHitTesting(false)
                Circle()
                    .strokeBorder(.white.opacity(0.9), lineWidth: 2)
                    .allowsHitTesting(false)
            }
            .clipShape(.rect(cornerRadius: 20))
            .contentShape(.rect)
            .gesture(
                DragGesture()
                    .updating($dragTranslation) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        offset = clamped(
                            CGSize(width: offset.width + value.translation.width, height: offset.height + value.translation.height),
                            zoom: zoom
                        )
                    }
                    .simultaneously(with:
                        MagnifyGesture()
                            .updating($pinchScale) { value, state, _ in state = value.magnification }
                            .onEnded { value in
                                zoom = min(max(zoom * value.magnification, 1), maxZoom)
                                offset = clamped(offset, zoom: zoom)
                            }
                    )
            )
            .accessibilityElement()
            .accessibilityLabel("Aperçu du recadrage")
    }

    /// Empêche de laisser un vide dans le rond
    private func clamped(_ proposed: CGSize, zoom: CGFloat) -> CGSize {
        let scale = baseScale * zoom
        let maxX = max(0, (pixelSize.width * scale - side) / 2)
        let maxY = max(0, (pixelSize.height * scale - side) / 2)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func crop() {
        let scale = baseScale * zoom
        let visible = side / scale
        let centerX = pixelSize.width / 2 - offset.width / scale
        let centerY = pixelSize.height / 2 - offset.height / scale
        let rect = CGRect(x: centerX - visible / 2, y: centerY - visible / 2, width: visible, height: visible)
        if let data = AvatarPhoto.crop(image, to: rect) {
            onCrop(data)
        }
        dismiss()
    }
}
