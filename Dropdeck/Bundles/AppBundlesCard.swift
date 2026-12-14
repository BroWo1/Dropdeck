import SwiftUI

/// Folder-style tiles of user-made app groups. A tile opens into its apps
/// inside the card; ⌥-click opens every app in it.
struct AppBundlesCard: DeckCard {
    static let title = "App Bundles"
    static let symbol = "square.grid.2x2"
    static let size = CardSize.full

    private var store: BundleStore { .shared }

    var body: some View {
        CardContainer(title: Self.title, symbol: Self.symbol) {
            Group {
                switch store.route {
                case .grid:
                    BundleGrid()
                case .folder(let id):
                    if let bundle = store.bundle(id) { BundleFolder(bundle: bundle) } else { BundleGrid() }
                case .editor(let id):
                    BundleEditor(editing: id.flatMap(store.bundle))
                        .id(id)
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
        }
    }
}

/// Four columns fill the card's 292 pt of usable width.
let bundleGridColumns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4)

// MARK: Grid

private struct BundleGrid: View {
    private var store: BundleStore { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: bundleGridColumns, spacing: 10) {
                ForEach(store.bundles) { BundleTile(bundle: $0) }
                NewBundleTile()
            }
            if let deleted = store.recentlyDeleted {
                HStack {
                    Text("Deleted “\(deleted.bundle.displayName)”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Undo") { withAnimation(.snappy(duration: 0.25)) { store.undoDelete() } }
                        .controlSize(.small)
                }
            }
        }
    }
}

private struct BundleTile: View {
    let bundle: AppBundle

    var body: some View {
        Button {
            if NSEvent.modifierFlags.contains(.option) {
                BundleActions.openAll(bundle)
            } else {
                BundleStore.shared.navigate(to: .folder(bundle.id))
            }
        } label: {
            TileLabel(title: bundle.displayName) { BundleIcon(apps: bundle.apps) }
        }
        .buttonStyle(.plain)
        .help("\(bundle.displayName). ⌥-click to open all.")
        .contextMenu { BundleMenuItems(bundle: bundle, includesOpenAll: true) }
        .accessibilityLabel(bundle.displayName)
        .accessibilityValue("\(bundle.apps.count) apps")
        .accessibilityHint("Shows the apps in this bundle")
        .accessibilityAction(named: "Open All") { BundleActions.openAll(bundle) }
    }
}

private struct NewBundleTile: View {
    var body: some View {
        Button {
            BundleStore.shared.navigate(to: .editor(editing: nil))
        } label: {
            TileLabel(title: "New") {
                RoundedRectangle(cornerRadius: BundleIcon.cornerRadius(56))
                    .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .overlay { Image(systemName: "plus").font(.title3).foregroundStyle(.secondary) }
                    .frame(width: 56, height: 56)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New Bundle")
    }
}

private struct TileLabel<Icon: View>: View {
    let title: String
    @ViewBuilder var icon: Icon
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 4) {
            icon
                .brightness(isHovered ? 0.04 : 0)
                .scaleEffect(isHovered ? 1.04 : 1)
            Text(title)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .onHover { hovering in
            withAnimation(.snappy(duration: 0.15)) { isHovered = hovering }
        }
    }
}

/// A rounded square with the first four apps' icons in a 2×2 grid.
struct BundleIcon: View {
    let apps: [AppRef]
    var size: CGFloat = 56

    static func cornerRadius(_ size: CGFloat) -> CGFloat { size * 0.24 }

    var body: some View {
        let padding = size * 6 / 56
        let spacing = size * 4 / 56
        let iconSize = (size - padding * 2 - spacing) / 2
        Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            GridRow { slot(0, iconSize); slot(1, iconSize) }
            GridRow { slot(2, iconSize); slot(3, iconSize) }
        }
        .frame(width: size, height: size)
        .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: Self.cornerRadius(size)))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func slot(_ index: Int, _ iconSize: CGFloat) -> some View {
        if index < apps.count {
            let app = AppLibrary.shared.resolve(apps[index])
            Image(nsImage: app.icon)
                .resizable()
                .frame(width: iconSize, height: iconSize)
                .opacity(app.isInstalled ? 1 : 0.4)
        } else {
            Color.clear.frame(width: iconSize, height: iconSize)
        }
    }
}

private struct BundleMenuItems: View {
    let bundle: AppBundle
    let includesOpenAll: Bool

    var body: some View {
        let hasRunning = BundleActions.hasRunningApps(bundle.apps)
        if includesOpenAll {
            Button("Open All") { BundleActions.openAll(bundle) }
        }
        Button("Quit All") { BundleActions.quitAll(bundle) }
            .disabled(!hasRunning)
        Button("Hide All") { BundleActions.hideAll(bundle) }
            .disabled(!hasRunning)
        Divider()
        Button("Edit…") { BundleStore.shared.navigate(to: .editor(editing: bundle.id)) }
        Button("Delete Bundle", role: .destructive) {
            withAnimation(.snappy(duration: 0.25)) { BundleStore.shared.delete(bundle.id) }
        }
    }
}

// MARK: Folder

private struct BundleFolder: View {
    let bundle: AppBundle

    var body: some View {
        let hasInstalled = bundle.apps.contains { AppLibrary.shared.resolve($0).isInstalled }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                BackButton(title: bundle.displayName)
                Spacer()
                Button("Open All") { BundleActions.openAll(bundle) }
                    .controlSize(.small)
                    .disabled(!hasInstalled)
                Menu {
                    BundleMenuItems(bundle: bundle, includesOpenAll: false)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More")
            }

            if bundle.apps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No apps in this bundle.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Add Apps", systemImage: "plus") {
                        BundleStore.shared.navigate(to: .editor(editing: bundle.id))
                    }
                    .controlSize(.small)
                }
            } else {
                LazyVGrid(columns: bundleGridColumns, spacing: 10) {
                    ForEach(bundle.apps) { AppCell(ref: $0, bundleID: bundle.id) }
                }
            }
        }
    }
}

struct BackButton: View {
    let title: String

    var body: some View {
        Button {
            BundleStore.shared.goBack()
        } label: {
            Label(title, systemImage: "chevron.left")
                .font(.callout.weight(.semibold))
                .lineLimit(1)
        }
        .buttonStyle(.borderless)
        .help("Back (Esc)")
    }
}

private struct AppCell: View {
    let ref: AppRef
    let bundleID: UUID

    var body: some View {
        let library = AppLibrary.shared
        let app = library.resolve(ref)
        let isRunning = library.runningIDs.contains(ref.bundleID)
        Button {
            BundleActions.open(ref)
        } label: {
            VStack(spacing: 3) {
                Image(nsImage: app.icon)
                    .resizable()
                    .frame(width: 40, height: 40)
                    .opacity(app.isInstalled ? 1 : 0.4)
                Text(app.name)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(app.isInstalled ? .primary : .tertiary)
                // Like the Dock's indicator.
                Circle()
                    .fill(.secondary)
                    .frame(width: 4, height: 4)
                    .opacity(isRunning ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(app.isInstalled ? app.name : "\(app.name) isn't installed")
        .contextMenu {
            if app.isInstalled {
                Button("Open") { BundleActions.open(ref) }
                if isRunning {
                    Button("Quit") { BundleActions.quit(ref) }
                    Button("Hide") { BundleActions.hide(ref) }
                }
                Button("Show in Finder") { BundleActions.showInFinder(ref) }
                Divider()
            }
            Button("Remove from Bundle") {
                withAnimation(.snappy(duration: 0.25)) {
                    BundleStore.shared.removeApps([ref.bundleID], from: bundleID)
                }
            }
        }
        .accessibilityLabel(app.name)
        .accessibilityValue(app.isInstalled ? (isRunning ? "Running" : "") : "Not installed")
    }
}
