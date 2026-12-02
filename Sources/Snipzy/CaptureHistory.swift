import AppKit
import ImageIO

extension Notification.Name {
    /// Posted by `CaptureHistory`; `userInfo["id"]` is set when only that entry's image changed.
    static let captureHistoryDidChange = Notification.Name("SnipzyCaptureHistoryDidChange")
    /// Distributed: the CLI changed history on disk; same `userInfo` as above.
    static let captureHistoryDidChangeExternally = Notification.Name("com.epulla.snipzy.historyDidChange")
}

struct HistoryEntry: Equatable {
    let id: String
    let url: URL
    let date: Date

    var title: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    /// Downsampled with ImageIO so lists never hold full-size captures.
    func thumbnail(fitting size: NSSize) -> NSImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height) * 2
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              image.width > 0, image.height > 0 else { return nil }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let scale = min(size.width / width, size.height / height, 1)
        return NSImage(cgImage: image, size: NSSize(width: width * scale, height: height * scale))
    }
}

@MainActor
final class CaptureHistory {
    static let limitKey = "historyLimit"
    static let defaultLimit = 10
    static let limitRange = 1...100
    static let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Snipzy/History")

    private let directory: URL
    private let defaults: UserDefaults

    init(directory: URL = CaptureHistory.defaultDirectory, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
    }

    var limit: Int {
        defaults.object(forKey: Self.limitKey) == nil
            ? Self.defaultLimit
            : min(max(defaults.integer(forKey: Self.limitKey), Self.limitRange.lowerBound), Self.limitRange.upperBound)
    }

    func entries() -> [HistoryEntry] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        ) else { return [] }
        return urls.compactMap { url in
            guard url.pathExtension == "png",
                  let stamp = Int64(url.deletingPathExtension().lastPathComponent.split(separator: "-").first ?? "")
            else { return nil }
            return HistoryEntry(id: url.deletingPathExtension().lastPathComponent, url: url,
                                date: Date(timeIntervalSince1970: Double(stamp) / 1000))
        }.sorted { $0.date > $1.date }
    }

    @discardableResult
    func add(_ png: Data, date: Date = Date()) -> String? {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let id = "\(Int64(date.timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(8))"
            try png.write(to: directory.appendingPathComponent("\(id).png"), options: .atomic)
            prune()
            notify()
            return id
        } catch { return nil }
    }

    /// CLI save: replaces the entry whose PNG equals `source` (capture → annotate stays one entry), else adds one.
    func save(_ png: Data, replacingEntryMatching source: Data?) throws -> (id: String, replaced: Bool) {
        try locked {
            if let source, let entry = entries().first(where: { (try? Data(contentsOf: $0.url)) == source }) {
                try png.write(to: entry.url, options: .atomic)
                notify(id: entry.id)
                return (entry.id, true)
            }
            guard let id = add(png) else { throw CocoaError(.fileWriteUnknown) }
            return (id, false)
        }
    }

    func contents(of id: String) -> Data? {
        try? Data(contentsOf: directory.appendingPathComponent("\(id).png"))
    }

    /// Overwrites `id` only while it still holds `expected`; otherwise (including unknown `expected`) keeps both versions by adding `png` as a new entry.
    /// Returns the entry `png` belongs to.
    @discardableResult
    func replace(id: String, with png: Data, expecting expected: Data?) -> String? {
        (try? locked {
            let url = directory.appendingPathComponent("\(id).png")
            guard let current = try? Data(contentsOf: url) else { return id }
            guard current == expected else { return add(png) }
            try png.write(to: url, options: .atomic)
            notify(id: id)
            return id
        }) ?? id
    }

    /// Serializes History writes across the app and CLI processes.
    private func locked<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let lock = open(directory.appendingPathComponent(".lock").path, O_CREAT | O_RDWR, 0o644)
        guard lock >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
        defer { flock(lock, LOCK_UN) }
        return try body()
    }

    func remove(id: String) throws {
        guard let entry = entries().first(where: { $0.id == id }) else { return }
        try FileManager.default.removeItem(at: entry.url)
        notify()
    }

    func clear() {
        for entry in entries() { try? FileManager.default.removeItem(at: entry.url) }
        notify()
    }

    func setLimit(_ n: Int) {
        defaults.set(min(max(n, Self.limitRange.lowerBound), Self.limitRange.upperBound), forKey: Self.limitKey)
        prune()
        notify()
    }

    func notify(id: String? = nil) {
        NotificationCenter.default.post(name: .captureHistoryDidChange, object: self, userInfo: id.map { ["id": $0] })
    }

    private func prune() {
        for entry in entries().dropFirst(limit) { try? FileManager.default.removeItem(at: entry.url) }
    }
}

/// Keeps each annotated entry's original image and annotations while the app runs, so drawings stay editable when switching back.
@MainActor
final class HistorySession {
    let history: CaptureHistory
    private var states: [String: (image: NSImage, annotations: [Annotation], revision: Data?)] = [:]

    init(history: CaptureHistory) {
        self.history = history
    }

    func forget(_ id: String) {
        states[id] = nil
    }

    /// `revision` is the entry's PNG as last saved by the editor holding this state.
    func store(_ id: String, image: NSImage, annotations: [Annotation], revision: Data? = nil) {
        let ids = Set(history.entries().map(\.id))
        states = states.filter { ids.contains($0.key) }
        states[id] = annotations.isEmpty ? nil : (image, annotations, revision)
    }

    /// Keeps the editable state if the file could not be deleted.
    func remove(_ id: String) throws {
        try history.remove(id: id)
        states[id] = nil
    }

    /// Session state if the entry was annotated this run, else the history PNG with no annotations.
    /// The image and `revision` come from one read, so the editor's overwrite check never pairs old content with newer bytes.
    func state(for id: String) -> (image: NSImage, annotations: [Annotation], revision: Data?)? {
        guard history.entries().contains(where: { $0.id == id }) else { return nil }
        if let state = states[id] { return state }
        guard let data = history.contents(of: id), let image = NSImage(data: data) else { return nil }
        return (image, [], data)
    }
}
