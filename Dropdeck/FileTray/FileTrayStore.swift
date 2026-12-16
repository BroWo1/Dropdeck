import AppKit
import Observation

/// A session-only reference. Recheck the file identity before sharing a path
/// so a replacement at the same location isn't silently dragged out.
nonisolated struct TrayFile: Identifiable, Sendable {
    struct Identity: Hashable, Sendable {
        let device: UInt64
        let inode: UInt64
    }

    let id = UUID()
    let url: URL
    let identity: Identity
    var isAvailable = true

    init?(_ url: URL) {
        guard let identity = Self.identity(at: url) else { return nil }
        self.url = url
        self.identity = identity
    }

    var isCurrent: Bool { Self.identity(at: url) == identity }

    private static func identity(at url: URL) -> Identity? {
        guard url.isFileURL,
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber else { return nil }
        return Identity(device: device.uint64Value, inode: inode.uint64Value)
    }
}

/// The tray outlives the card and popover. No file data or paths go into defaults.
@Observable
final class FileTrayStore: NSObject {
    static let shared = FileTrayStore()
    private(set) var files: [TrayFile] = []
    private(set) var message: String?
    private(set) var selection: Set<UUID> = []
    private var selectionAnchor: UUID?
    private var draggedIDs: Set<UUID> = []
    var isDragging: Bool { !draggedIDs.isEmpty }

    @ObservationIgnored private var dismissMessage: Task<Void, Never>?

    func add(_ urls: [URL]) async {
        let candidates = await Task.detached(priority: .userInitiated) {
            urls.compactMap(TrayFile.init)
        }.value
        var seen = Set(files.map(\.identity))
        let newFiles = candidates.filter { seen.insert($0.identity).inserted }
        files.append(contentsOf: newFiles)
        let skipped = urls.count - candidates.count
        if skipped > 0 {
            showMessage("Skipped \(skipped) · Files only")
        } else if newFiles.isEmpty {
            showMessage("Already in tray")
        } else {
            message = nil
        }
    }

    func refresh() async {
        let snapshot = files
        let missing = await Task.detached(priority: .utility) {
            Set(snapshot.filter { !$0.isCurrent }.map(\.id))
        }.value
        guard !Task.isCancelled else { return }
        for index in files.indices {
            let available = !missing.contains(files[index].id)
            if files[index].isAvailable != available { files[index].isAvailable = available }
        }
    }

    func select(_ id: UUID, extending: Bool = false, toggling: Bool = false) {
        guard let index = files.firstIndex(where: { $0.id == id }) else { return }
        if extending, let selectionAnchor, let anchor = files.firstIndex(where: { $0.id == selectionAnchor }) {
            let range = files[min(anchor, index)...max(anchor, index)].map(\.id)
            selection = toggling ? selection.union(range) : Set(range)
        } else if toggling {
            if selection.insert(id).inserted {
                selectionAnchor = id
            } else {
                deselect([id])
            }
        } else {
            selection = [id]
            selectionAnchor = id
        }
        message = nil
    }

    func clearSelection() {
        selection.removeAll()
        selectionAnchor = nil
    }

    func actionIDs(for id: UUID) -> Set<UUID> {
        selection.contains(id) ? selection : [id]
    }

    /// Validate the entire selection before starting a drag or replacing the clipboard.
    func validatedURLs(for ids: Set<UUID>) -> [URL]? {
        var urls: [URL] = []
        for index in files.indices where ids.contains(files[index].id) {
            let current = files[index].isCurrent
            if current != files[index].isAvailable { files[index].isAvailable = current }
            if current { urls.append(files[index].url) }
        }
        guard !urls.isEmpty, urls.count == ids.count else {
            showMessage(ids.count > 1 ? "Selection includes unavailable files" : "File unavailable")
            return nil
        }
        return urls
    }

    func remove(_ id: UUID) {
        remove([id])
    }

    func remove(_ ids: Set<UUID>) {
        files.removeAll { ids.contains($0.id) }
        deselect(ids)
        message = nil
    }

    private func deselect(_ ids: Set<UUID>) {
        selection.subtract(ids)
        if let selectionAnchor, ids.contains(selectionAnchor) {
            self.selectionAnchor = files.first { selection.contains($0.id) }?.id
        }
    }

    func beginDrag(_ id: UUID) -> [URL]? {
        let ids = actionIDs(for: id)
        guard !isDragging, let urls = validatedURLs(for: ids) else { return nil }
        draggedIDs = ids
        return urls
    }

    func endDrag(_ operation: NSDragOperation) {
        if isDragging && operation == .copy { remove(draggedIDs) }
        draggedIDs.removeAll()
    }

    func showMessage(_ text: String) {
        message = text
        dismissMessage?.cancel()
        dismissMessage = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.message = nil }
        }
    }
}
