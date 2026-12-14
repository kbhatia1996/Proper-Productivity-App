import SwiftUI
import PhotosUI
import ImageIO
import UIKit

struct NestCoverView: View {
    @EnvironmentObject var firebaseService: FirebaseService
    let nestId: String
    var hasBanner = false
    @State private var selection: PhotosPickerItem?
    @State private var isSaving = false
    @State private var showRemoveConfirmation = false
    @State private var operationError: String?
    @State private var draft: CoverDraft?
    @State private var showPhotoPicker = false

    private struct CoverDraft: Identifiable {
        let id = UUID()
        let data: Data
        let image: UIImage
        let layout: NestCover.Layout
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle()
                .fill(SoloLevellingTheme.progressAccent.opacity(0.15))
                .aspectRatio(4, contentMode: .fit)
                .overlay {
                    if let image = firebaseService.nestCoverImage {
                        NestCoverPhoto(image: image, layout: firebaseService.nestCoverLayout)
                            .accessibilityLabel("Shared nest cover photo")
                    } else {
                        Label(firebaseService.isNestCoverLoading ? "Loading cover..." : "Your shared space", systemImage: "photo")
                            .font(.caption)
                            .foregroundColor(SoloLevellingTheme.silverWhite)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    if hasBanner {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(SoloLevellingTheme.brightGold, lineWidth: 2)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if hasBanner {
                        Image(systemName: "star.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(SoloLevellingTheme.brightGold)
                            .padding(10)
                            .background(SoloLevellingTheme.deepBlack.opacity(0.8), in: Circle())
                            .padding(6)
                            .accessibilityLabel("Nest Banner active")
                    }
                }
                .overlay(alignment: .topTrailing) {
                    Menu {
                        Button {
                            showPhotoPicker = true
                        } label: {
                            Label(firebaseService.nestCoverImage == nil ? "Add cover photo" : "Change cover photo",
                                  systemImage: "photo.badge.plus")
                        }
                        if let data = firebaseService.nestCoverData, let image = firebaseService.nestCoverImage {
                            Button {
                                draft = CoverDraft(data: data, image: image, layout: firebaseService.nestCoverLayout)
                            } label: {
                                Label("Adjust cover", systemImage: "crop")
                            }
                        }
                        if firebaseService.nestCoverImage != nil || firebaseService.nestCoverError != nil {
                            Button(role: .destructive) { showRemoveConfirmation = true } label: {
                                Label("Remove cover photo", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(SoloLevellingTheme.silverWhite)
                            .frame(width: 44, height: 44)
                            .background(SoloLevellingTheme.deepBlack.opacity(0.8))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Cover photo options")
                    .disabled(isSaving || firebaseService.isNestCoverLoading)
                    .padding(6)
                }

            Text(isSaving ? "Preparing cover..." : "Shared with your nest. Use the options icon to change your cover.")
                .font(.system(size: 10))
                .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.6))
            if let error = operationError ?? firebaseService.nestCoverError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(SoloLevellingTheme.silverWhite)
                    .accessibilityAddTraits(.updatesFrequently)
                if firebaseService.nestCoverError != nil {
                    Button("Retry loading cover") { firebaseService.observeNestCover(nestId: nestId) }
                        .font(.caption)
                        .foregroundColor(SoloLevellingTheme.brightGold)
                }
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selection, matching: .images)
        .sheet(item: $draft) { draft in
            NestCoverEditor(nestId: nestId, data: draft.data, image: draft.image, initialLayout: draft.layout)
        }
        .confirmationDialog("Remove the cover photo for both nest members?", isPresented: $showRemoveConfirmation, titleVisibility: .visible) {
            Button("Remove cover photo", role: .destructive) {
                _Concurrency.Task { @MainActor in await save(data: nil) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: selection) { item in
            guard let item = item else { return }
            isSaving = true
            operationError = nil
            let pigeonId = firebaseService.currentPigeon?.id
            _Concurrency.Task { @MainActor in
                defer { isSaving = false; selection = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw NestCover.PhotoError.invalidImage
                    }
                    let jpeg = try Self.preparePhoto(data)
                    guard firebaseService.currentNest?.id == nestId,
                          firebaseService.currentPigeon?.id == pigeonId else { throw NestCover.PhotoError.noMembership }
                    guard let image = UIImage(data: jpeg) else { throw NestCover.PhotoError.invalidImage }
                    draft = CoverDraft(data: jpeg, image: image, layout: NestCover.Layout())
                } catch {
                    operationError = "Could not prepare nest cover. \(error.localizedDescription)"
                }
            }
        }
    }

    @MainActor
    private func save(data: Data?) async {
        isSaving = true
        operationError = nil
        defer { isSaving = false }
        do {
            try await firebaseService.saveNestCover(jpegData: data, nestId: nestId)
        } catch {
            operationError = "Could not remove nest cover. \(error.localizedDescription)"
        }
    }

    private static func preparePhoto(_ data: Data) throws -> Data {
        guard data.count <= NestCover.maxInputBytes else { throw NestCover.PhotoError.inputTooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber else {
            throw NestCover.PhotoError.invalidImage
        }
        guard width.doubleValue * height.doubleValue <= 50_000_000 else { throw NestCover.PhotoError.tooManyPixels }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw NestCover.PhotoError.invalidImage
        }
        let image = UIImage(cgImage: thumbnail)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let cover = UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: image.size))
            image.draw(at: .zero)
        }

        for quality: CGFloat in [0.85, 0.7, 0.55, 0.4, 0.25] {
            if let jpeg = cover.jpegData(compressionQuality: quality), jpeg.count <= NestCover.maxBytes {
                return jpeg
            }
        }
        throw NestCover.PhotoError.outputTooLarge
    }
}

private struct NestCoverPhoto: View {
    let image: UIImage
    let layout: NestCover.Layout
    var showsOverflow = false

    var body: some View {
        GeometryReader { geometry in
            let cropWidth = showsOverflow ? geometry.size.width * 0.9 : geometry.size.width
            let cropLeft = (geometry.size.width - cropWidth) / 2
            let cropHeight = showsOverflow ? cropWidth / 4 : geometry.size.height
            let cropTop = (geometry.size.height - cropHeight) / 2
            let frame = layout.frame(imageWidth: Double(image.size.width), imageHeight: Double(image.size.height),
                                     viewportWidth: Double(cropWidth), viewportHeight: Double(cropHeight))
            ZStack(alignment: .topLeading) {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: CGFloat(frame.width), height: CGFloat(frame.height))
                    .offset(x: CGFloat(frame.x) + cropLeft, y: CGFloat(frame.y) + cropTop)
                if showsOverflow {
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: geometry.size))
                        path.addRect(CGRect(x: cropLeft, y: cropTop, width: cropWidth, height: cropHeight))
                    }
                    .fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)
                    Rectangle()
                        .strokeBorder(SoloLevellingTheme.brightGold, lineWidth: 2)
                        .frame(width: cropWidth, height: cropHeight)
                        .offset(x: cropLeft, y: cropTop)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .clipped()
    }
}

private struct NestCoverEditor: View {
    @EnvironmentObject var firebaseService: FirebaseService
    @Environment(\.dismiss) private var dismiss
    let nestId: String
    let data: Data
    let image: UIImage
    @State private var layout: NestCover.Layout
    @State private var dragStart: NestCover.Layout?
    @State private var zoomStart: Double?
    @State private var isSaving = false
    @State private var error: String?

    init(nestId: String, data: Data, image: UIImage, initialLayout: NestCover.Layout) {
        self.nestId = nestId
        self.data = data
        self.image = image
        _layout = State(initialValue: initialLayout)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Drag anywhere on the photo, including the dimmed area. Pinch or use the slider to zoom. Only the bright rectangle appears on your cover.")
                        .font(.subheadline)
                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.7))
                    GeometryReader { geometry in
                        NestCoverPhoto(image: image, layout: layout, showsOverflow: true)
                            .contentShape(Rectangle())
                            .gesture(DragGesture().onChanged { value in
                                guard !isSaving else { return }
                                if dragStart == nil { dragStart = layout }
                                var origin = dragStart ?? layout
                                origin.zoom = layout.zoom
                                layout = origin.panned(
                                    deltaX: Double(value.translation.width), deltaY: Double(value.translation.height),
                                    imageWidth: Double(image.size.width), imageHeight: Double(image.size.height),
                                    viewportWidth: Double(geometry.size.width * 0.9), viewportHeight: Double(geometry.size.width * 0.9 / 4))
                            }.onEnded { _ in dragStart = nil })
                            .simultaneousGesture(MagnificationGesture().onChanged { value in
                                guard !isSaving else { return }
                                if zoomStart == nil { zoomStart = layout.zoom }
                                layout.zoom = min(4, max(1, (zoomStart ?? layout.zoom) * Double(value)))
                            }.onEnded { _ in zoomStart = nil })
                            .accessibilityLabel("Cover photo position")
                            .accessibilityAction(named: "Move photo left") { layout.positionX = min(1, layout.positionX + 0.05) }
                            .accessibilityAction(named: "Move photo right") { layout.positionX = max(0, layout.positionX - 0.05) }
                            .accessibilityAction(named: "Move photo up") { layout.positionY = min(1, layout.positionY + 0.05) }
                            .accessibilityAction(named: "Move photo down") { layout.positionY = max(0, layout.positionY - 0.05) }
                    }
                    .aspectRatio(4.0 / 3, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    HStack {
                        Text("Zoom")
                        Spacer()
                        Text(String(format: "%.2fx", layout.zoom)).monospacedDigit()
                    }
                    Slider(value: $layout.zoom, in: 1...4, step: 0.05)
                        .accessibilityLabel("Cover zoom")
                        .disabled(isSaving)
                    Button("Reset layout") { layout = NestCover.Layout() }
                        .disabled(isSaving)
                    if let error = error {
                        Text(error).font(.caption).foregroundColor(SoloLevellingTheme.silverWhite)
                    }
                }
                .padding()
            }
            .foregroundColor(SoloLevellingTheme.silverWhite)
            .tint(SoloLevellingTheme.brightGold)
            .background(SoloLevellingTheme.deepBlack.ignoresSafeArea())
            .navigationTitle("Frame your cover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving..." : "Save cover") {
                        isSaving = true
                        error = nil
                        _Concurrency.Task { @MainActor in
                            defer { isSaving = false }
                            do {
                                try await firebaseService.saveNestCover(jpegData: data, nestId: nestId, layout: layout)
                                dismiss()
                            } catch {
                                self.error = "Could not save nest cover. \(error.localizedDescription)"
                            }
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }
}
