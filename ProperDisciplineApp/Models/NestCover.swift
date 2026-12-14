import Foundation

enum NestCover {
    static let maxBytes = 180 * 1024
    static let maxInputBytes = 15 * 1024 * 1024

    struct Layout: Codable, Equatable {
        var positionX = 0.5
        var positionY = 0.5
        var zoom = 1.0

        enum CodingKeys: String, CodingKey {
            case positionX = "position_x"
            case positionY = "position_y"
            case zoom
        }

        var isValid: Bool {
            positionX.isFinite && positionY.isFinite && zoom.isFinite
                && (0...1).contains(positionX) && (0...1).contains(positionY) && (1...4).contains(zoom)
        }

        func frame(imageWidth: Double, imageHeight: Double, viewportWidth: Double, viewportHeight: Double)
            -> (width: Double, height: Double, x: Double, y: Double) {
            let scale = max(viewportWidth / imageWidth, viewportHeight / imageHeight) * zoom
            let width = imageWidth * scale
            let height = imageHeight * scale
            return (width, height, (viewportWidth - width) * positionX, (viewportHeight - height) * positionY)
        }

        func panned(deltaX: Double, deltaY: Double, imageWidth: Double, imageHeight: Double,
                    viewportWidth: Double, viewportHeight: Double) -> Layout {
            let frame = self.frame(imageWidth: imageWidth, imageHeight: imageHeight, viewportWidth: viewportWidth, viewportHeight: viewportHeight)
            var result = self
            if frame.width > viewportWidth {
                result.positionX = min(1, max(0, positionX - deltaX / (frame.width - viewportWidth)))
            }
            if frame.height > viewportHeight {
                result.positionY = min(1, max(0, positionY - deltaY / (frame.height - viewportHeight)))
            }
            return result
        }
    }

    struct Photo: Decodable {
        let imageBase64: String
        let contentType: String
        let layout: Layout

        enum CodingKeys: String, CodingKey {
            case imageBase64 = "image_base64"
            case contentType = "content_type"
            case layout
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            imageBase64 = try values.decode(String.self, forKey: .imageBase64)
            contentType = try values.decode(String.self, forKey: .contentType)
            layout = values.contains(.layout) ? try values.decode(Layout.self, forKey: .layout) : Layout()
            guard layout.isValid else { throw PhotoError.invalidLayout }
        }
    }

    static func jpegData(from base64: String) throws -> Data {
        guard base64.utf8.count <= maxBytes * 4 / 3,
              let data = Data(base64Encoded: base64),
              data.count >= 4, data.count <= maxBytes,
              data.starts(with: [0xFF, 0xD8, 0xFF]) else {
            throw PhotoError.invalidImage
        }
        return data
    }

    enum PhotoError: LocalizedError {
        case invalidImage, inputTooLarge, tooManyPixels, outputTooLarge, noMembership, invalidLayout

        var errorDescription: String? {
            switch self {
            case .invalidImage: return "This photo could not be opened. Try a JPEG or PNG."
            case .inputTooLarge: return "Choose a photo smaller than 15 MB."
            case .tooManyPixels: return "Choose a photo with no more than 50 megapixels."
            case .outputTooLarge: return "This photo is too detailed to fit. Try a simpler photo."
            case .noMembership: return "Sign in as a member of this nest to change its cover."
            case .invalidLayout: return "The cover layout is invalid. Replace the photo or reset its layout."
            }
        }
    }
}
