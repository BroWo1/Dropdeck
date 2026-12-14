import SwiftUI
import UniformTypeIdentifiers

/// Creates or edits a bundle inside the panel: a name and a searchable,
/// checkable list of apps. Apps keep the order they were checked in.
struct BundleEditor: View {
    let editing: AppBundle?

    @State private var name = ""
    @State private var selection: [AppRef] = []
    @State private var search = ""
    @State private var running: [AppEntry] = []
    @FocusState private var isNameFocused: Bool

    private var store: BundleStore { .shared }
    private var library: AppLibrary { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                BackButton(title: editing == nil ? "New Bundle" : "Edit Bundle")
                Spacer()
                if let editing {
                    Button("Delete Bundle", role: .destructive) {
                        withAnimation(.snappy(duration: 0.25)) { store.delete(editing.id) }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 10) {
                BundleIcon(apps: selection, size: 40)
                TextField(defaultName, text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
                    .accessibilityLabel("Bundle name")
            }

            TextField("Search Apps", text: $search)
                .textFieldStyle(.roundedBorder)

            AppPickerList(
                running: running,
                installed: library.installed,
                selection: $selection,
                search: search
            )
            .frame(height: 220)
            .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 8))

            HStack {
                Text(selection.count == 1 ? "1 app selected" : "\(selection.count) apps selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { store.goBack() }
                Button("Done", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection.isEmpty)
            }
            .controlSize(.small)
        }
        .onAppear {
            name = editing?.name ?? ""
            selection = editing?.apps ?? []
            running = library.runningApps()
            isNameFocused = editing == nil
        }
        .task { await library.loadInstalled() }
    }

    /// Named after the first app's category until the user types a name.
    private var defaultName: String {
        let first = selection.first.flatMap { ref in library.installed?.first { $0.id == ref.bundleID } }
        return AppCategory.defaultBundleName(firstAppCategory: first?.category)
    }

    private func save() {
        guard !selection.isEmpty else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? defaultName : trimmed
        if let editing {
            store.update(editing.id, name: finalName, apps: selection)
            store.navigate(to: .folder(editing.id))
        } else {
            store.create(name: finalName, apps: selection)
            store.navigate(to: .grid)
        }
    }
}

private struct AppPickerList: View {
    let running: [AppEntry]
    let installed: [AppEntry]?
    @Binding var selection: [AppRef]
    let search: String

    var body: some View {
        let runningIDs = Set(running.map(\.id))
        let installedIDs = Set((installed ?? []).map(\.id))
        let runningRows = filtered(running)
        let otherRows = filtered((installed ?? []).filter { !runningIDs.contains($0.id) })
        // Apps in the bundle that are neither running nor installed, so they
        // can still be unchecked.
        let missingRows = installed == nil ? [] : filtered(selection
            .filter { !runningIDs.contains($0.bundleID) && !installedIDs.contains($0.bundleID) }
            .map { AppEntry(ref: $0, name: $0.fallbackName) })

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !runningRows.isEmpty {
                    header("Running")
                    ForEach(runningRows) { row($0) }
                }
                header("All Apps")
                if installed == nil {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                        .padding(8)
                } else if otherRows.isEmpty {
                    Text(search.isEmpty ? "No other apps" : "No apps match “\(search)”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                } else {
                    ForEach(otherRows) { row($0) }
                }
                if !missingRows.isEmpty {
                    header("Not Installed")
                    ForEach(missingRows) { row($0, isMissing: true) }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func filtered(_ entries: [AppEntry]) -> [AppEntry] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private func header(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }

    private func row(_ entry: AppEntry, isMissing: Bool = false) -> some View {
        let isSelected = selection.contains { $0.bundleID == entry.id }
        return Button {
            if isSelected {
                selection.removeAll { $0.bundleID == entry.id }
            } else {
                selection.append(entry.ref)
            }
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: isMissing
                      ? NSWorkspace.shared.icon(for: .application)
                      : AppLibrary.shared.icon(atPath: entry.ref.path))
                    .resizable()
                    .frame(width: 18, height: 18)
                    .opacity(isMissing ? 0.4 : 1)
                Text(entry.name)
                    .lineLimit(1)
                    .foregroundStyle(isMissing ? .secondary : .primary)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
