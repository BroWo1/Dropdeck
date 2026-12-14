import AppKit
import SwiftUI

/// Connected external drives, with one button to eject them all.
struct DrivesCard: DeckCard {
    static let title = "Drives"
    static let symbol = "externaldrive"
    static let size = CardSize.half

    private var model: DrivesModel { .shared }

    var body: some View {
        CardContainer(title: Self.title, symbol: Self.symbol) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(headline)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(model.drives.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    if !model.drives.isEmpty {
                        Button {
                            model.ejectAll()
                        } label: {
                            Image(systemName: "eject.fill")
                        }
                        .buttonStyle(.borderless)
                        .disabled(model.isEjecting)
                        .help(model.drives.count == 1 ? "Eject “\(model.drives[0].name)”" : "Eject All")
                        .accessibilityLabel("Eject All")
                    }
                }
                Text(model.failure ?? caption)
                    .font(.caption)
                    .foregroundStyle(model.failure == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .contain)
        }
        .contextMenu {
            ForEach(model.drives) { drive in
                Button("Eject “\(drive.name)”") { model.eject([drive]) }
            }
            if !model.drives.isEmpty {
                Divider()
                ForEach(model.drives) { drive in
                    Button("Show “\(drive.name)” in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([drive.url])
                        PanelState.shared.close()
                    }
                }
            }
        }
    }

    private var headline: String {
        if model.isEjecting { return "Ejecting…" }
        switch model.drives.count {
        case 0: return "None"
        case 1: return "1 drive"
        case let count: return "\(count) drives"
        }
    }

    private var caption: String {
        model.drives.isEmpty ? "No external drives" : DriveInfo.summary(model.drives)
    }
}
