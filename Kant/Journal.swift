import Foundation
import ImageIO
import UIKit

// MARK: - Bake journal

/// One finished bake: the recipe as it was made and how it turned out.
struct BakeEntry: Codable, Equatable, Identifiable {
    /// Quick notes the owner can tap instead of typing. Stored as plain text, so the list can change freely.
    static let quickTags = ["Perfect crust", "Great rise", "Too sticky", "Tore when stretching", "Burnt bottom", "Pale"]
    static let ratingRange = 1...5
    static let ratingWords = ["Poor", "Okay", "Good", "Great", "Perfect"]

    /// Where the bake is: every batch is in the journal from "Start batch" on.
    enum Status: String, Codable { case baking, baked, notBaked }

    var id = UUID()
    /// When it was baked (or stopped); while baking, when the batch was started.
    var date: Date
    var settings: DoughSettings
    /// When the dough was mixed ("Start batch"); nil for entries from older versions.
    var startedAt: Date? = nil
    var status: Status = .baked
    /// 1–5, or nil when not rated.
    var rating: Int? = nil
    var note = ""
    var tags: [String] = []
    /// File name of the photo in the photo store, if any.
    var photo: String? = nil

    init(id: UUID = UUID(), date: Date, settings: DoughSettings, startedAt: Date? = nil, status: Status = .baked,
         rating: Int? = nil, note: String = "", tags: [String] = [], photo: String? = nil) {
        self.id = id
        self.date = date
        self.settings = settings
        self.startedAt = startedAt
        self.status = status
        self.rating = Self.validRating(rating)
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tags = tags
        self.photo = photo
    }

    private enum CodingKeys: String, CodingKey { case id, date, settings, startedAt, status, rating, note, tags, photo }

    /// Tolerant decoding: only the date is required, so entries survive fields being added or dropped.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        date = try c.decode(Date.self, forKey: .date)
        settings = (try? c.decodeIfPresent(DoughSettings.self, forKey: .settings)) ?? DoughSettings()
        startedAt = try? c.decodeIfPresent(Date.self, forKey: .startedAt)
        status = (try? c.decodeIfPresent(Status.self, forKey: .status)) ?? .baked
        rating = Self.validRating(try? c.decodeIfPresent(Int.self, forKey: .rating))
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []
        photo = try? c.decodeIfPresent(String.self, forKey: .photo)
    }

    static func validRating(_ r: Int?) -> Int? {
        r.flatMap { ratingRange.contains($0) ? $0 : nil }
    }

    /// "6 × 36 cm regular"
    var summary: String { settings.bakeSummary }

    /// First non-empty line of the note, for list rows.
    var noteFirstLine: String? {
        note.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }

    var ratingWord: String? { rating.map { Self.ratingWords[$0 - 1] } }

    /// "In progress" / "Not baked"; nil for a finished bake.
    var statusLabel: String? {
        switch status {
        case .baking: "In progress"
        case .notBaked: "Not baked"
        case .baked: nil
        }
    }

    /// Mixing to baking, e.g. "3 days 2 h"; nil without a start time.
    var doughAge: String? {
        guard let startedAt, status == .baked, date > startedAt else { return nil }
        let hours = Int((date.timeIntervalSince(startedAt) / 3600).rounded())
        let d = hours / 24, h = hours % 24
        if d == 0 { return "\(h) h" }
        return h == 0 ? (d == 1 ? "1 day" : "\(d) days") : "\(d) day\(d == 1 ? "" : "s") \(h) h"
    }
}

extension DoughSettings {
    /// "6 × 36 cm regular"
    var bakeSummary: String {
        "\(count) × \(Int(diameterCm)) cm \(glutenFree ? "gluten-free" : thickness.rawValue.lowercased())"
    }
}

/// What the "How did it go?" form edits. The picked photo stays in memory until the bake is saved.
struct BakeDraft {
    var rating: Int? = nil
    var tags: [String] = []
    var note = ""
    /// Photo already stored for the entry being edited.
    var photo: String? = nil
    /// Newly picked photo, not yet written to disk.
    var newImage: UIImage? = nil

    init() {}

    init(_ entry: BakeEntry) {
        rating = entry.rating
        tags = entry.tags
        note = entry.note
        photo = entry.photo
    }

    mutating func toggle(_ tag: String) {
        if let i = tags.firstIndex(of: tag) { tags.remove(at: i) } else { tags.append(tag) }
    }
}

/// Decodes to nil instead of failing, so one bad element does not take the whole list with it.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

// MARK: - Photos

/// Bake photos live as JPEG files in Application Support, never in UserDefaults.
final class PhotoStore {
    static let shared = PhotoStore()
    static let maxSide: CGFloat = 1600

    let directory: URL
    private let cache = NSCache<NSString, UIImage>()

    init(directory: URL? = nil) {
        self.directory = directory ?? URL.applicationSupportDirectory.appending(path: "BakePhotos", directoryHint: .isDirectory)
    }

    func url(for name: String) -> URL { directory.appending(path: name) }

    /// Pixel size after fitting the longest side into `maxSide`. Never upscales.
    static func scaledSize(for size: CGSize, maxSide: CGFloat = PhotoStore.maxSide) -> CGSize {
        let longest = max(size.width, size.height)
        guard longest > maxSide, longest > 0 else { return CGSize(width: size.width.rounded(), height: size.height.rounded()) }
        let k = maxSide / longest
        return CGSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
    }

    static func downscaled(_ image: UIImage, maxSide: CGFloat = PhotoStore.maxSide) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let target = scaledSize(for: pixels, maxSide: maxSide)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// Downscales and writes the image. Returns its file name, or nil if it could not be written.
    @discardableResult
    func save(_ image: UIImage) -> String? {
        guard let data = Self.downscaled(image).jpegData(compressionQuality: 0.8) else { return nil }
        let name = "\(UUID().uuidString).jpg"
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url(for: name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    func image(_ name: String) -> UIImage? {
        UIImage(contentsOfFile: url(for: name).path)
    }

    /// Small decoded copy for list rows, cached in memory.
    func thumbnail(_ name: String, maxSide: CGFloat = 240) -> UIImage? {
        let key = "\(name)-\(Int(maxSide))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let source = CGImageSourceCreateWithURL(url(for: name) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: key)
        return image
    }

    func delete(_ name: String) {
        try? FileManager.default.removeItem(at: url(for: name))
    }
}
