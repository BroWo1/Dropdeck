import AppKit

/// A mounted drive that can be ejected: external disks, SD cards, disk
/// images and network shares.
nonisolated struct DriveInfo: Identifiable, Equatable, Sendable {
    var url: URL
    var name: String

    var id: String { url.path }

    /// Ejectable or removable media, and network shares, which Finder also
    /// lists with an eject button. The startup disk and internal volumes are not.
    static func isListed(ejectable: Bool, removable: Bool, local: Bool, path: String) -> Bool {
        guard path != "/" else { return false }
        return ejectable || removable || !local
    }

    static func scan() -> [DriveInfo] {
        let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsLocalKey, .volumeLocalizedNameKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  isListed(ejectable: values.volumeIsEjectable ?? false,
                           removable: values.volumeIsRemovable ?? false,
                           local: values.volumeIsLocal ?? true,
                           path: url.path)
            else { return nil }
            return DriveInfo(url: url, name: values.volumeLocalizedName ?? url.lastPathComponent)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// "Backup", "Backup, Photos", "Backup, Photos +1".
    static func summary(_ drives: [DriveInfo]) -> String {
        let shown = drives.prefix(2).map(\.name).joined(separator: ", ")
        return drives.count > 2 ? "\(shown) +\(drives.count - 2)" : shown
    }
}

/// Connected drives, kept current as drives mount and unmount.
@Observable
final class DrivesModel {
    static let shared = DrivesModel()

    private(set) var drives: [DriveInfo] = []
    private(set) var isEjecting = false
    /// Why the last eject failed, until drives change or the next eject.
    private(set) var failure: String?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { DrivesModel.shared.refresh() }
            })
        }
    }

    func refresh() {
        let current = DriveInfo.scan()
        if current != drives { failure = nil }
        drives = current
    }

    func ejectAll() {
        eject(drives)
    }

    /// Ejects off the main thread: a busy drive can take seconds to refuse.
    func eject(_ targets: [DriveInfo]) {
        guard !targets.isEmpty, !isEjecting else { return }
        isEjecting = true
        failure = nil
        Task {
            let failed = await Task.detached(priority: .userInitiated) {
                targets.filter { drive in
                    (try? NSWorkspace.shared.unmountAndEjectDevice(at: drive.url)) == nil
                }
            }.value
            isEjecting = false
            refresh()
            if let first = failed.first {
                failure = failed.count == 1 ? "“\(first.name)” is in use" : "\(failed.count) drives are in use"
            }
        }
    }
}
