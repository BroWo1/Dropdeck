import SwiftUI
import UniformTypeIdentifiers

/// Bundle management in a real window, where the Open dialog and dragging
/// apps in from Finder work. The panel closes on any click outside it.
struct BundlesSettingsView: View {
    @State private var selectedID: UUID?

    private var store: BundleStore { .shared }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selectedID) {
                    ForEach(store.bundles) { bundle in
                        Label {
                            Text(bundle.displayName).lineLimit(1)
                        } icon: {
                            BundleIcon(apps: bundle.apps, size: 20)
                        }
                        .tag(bundle.id)
                    }
                    .onMove { store.move(fromOffsets: $0, toOffset: $1) }
                }
                Divider()
                HStack(spacing: 0) {
                    Button {
                        selectedID = store.create(name: "New Bundle", apps: [])
                    } label: {
                        Image(systemName: "plus").frame(width: 24, height: 20)
                    }
                    .help("New Bundle")
                    Button {
                        guard let selectedID else { return }
                        store.delete(selectedID)
                        self.selectedID = store.bundles.first?.id
                    } label: {
                        Image(systemName: "minus").frame(width: 24, height: 20)
                    }
                    .disabled(selectedID == nil)
                    .help("Delete Bundle")
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(4)
            }
            .frame(width: 170)

            Divider()

            if let id = selectedID, let bundle = store.bundle(id) {
                BundleDetail(bundle: bundle)
                    .id(id)
            } else {
                Text(store.bundles.isEmpty ? "No bundles yet. Click + to make one." : "Select a bundle.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 460, height: 380)
        .onAppear { selectedID = selectedID ?? store.bundles.first?.id }
    }
}

private struct BundleDetail: View {
    let bundle: AppBundle
    @State private var selectedApps: Set<String> = []
    @State private var isDropTargeted = false

    private var store: BundleStore { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: Binding(
                get: { bundle.name },
                set: { store.rename(bundle.id, to: $0) }
            ))
            .textFieldStyle(.roundedBorder)

            List(selection: $selectedApps) {
                ForEach(bundle.apps) { ref in
                    let app = AppLibrary.shared.resolve(ref)
                    HStack(spacing: 8) {
                        Image(nsImage: app.icon)
                            .resizable()
                            .frame(width: 18, height: 18)
                            .opacity(app.isInstalled ? 1 : 0.4)
                        Text(app.name).lineLimit(1)
                        Spacer()
                        if !app.isInstalled {
                            Text("Not installed").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tag(ref.bundleID)
                    .contextMenu {
                        Button("Remove from Bundle") { remove([ref.bundleID]) }
                    }
                }
                .onMove { store.moveApps(in: bundle.id, fromOffsets: $0, toOffset: $1) }
            }
            .onDeleteCommand { remove(selectedApps) }
            .overlay {
                if bundle.apps.isEmpty {
                    Text("Drag apps here from Finder,\nor click Add App…")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .opacity(isDropTargeted ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .dropDestination(for: URL.self) { urls, _ in
                let refs = urls.compactMap { AppCatalog.entry(at: $0)?.ref }
                guard !refs.isEmpty else { return false }
                store.addApps(refs, to: bundle.id)
                return true
            } isTargeted: { isDropTargeted = $0 }

            HStack {
                Button("Add App…", action: chooseApps)
                Button("Remove") { remove(selectedApps) }
                    .disabled(selectedApps.isEmpty)
                Spacer()
                Text("Drag to reorder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }

    private func remove(_ ids: Set<String>) {
        store.removeApps(ids, from: bundle.id)
        selectedApps.subtract(ids)
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        store.addApps(panel.urls.compactMap { AppCatalog.entry(at: $0)?.ref }, to: bundle.id)
    }
}
