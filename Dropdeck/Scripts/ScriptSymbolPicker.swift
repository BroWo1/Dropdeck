import AppKit
import SwiftUI

extension CustomScript {
    // A saved symbol can be unavailable on an older version of macOS.
    @MainActor var displaySymbol: String {
        ScriptSymbols.resolved(symbol)
    }
}

enum ScriptSymbols {
    static let suggestions = [
        CustomScript.defaultSymbol, "terminal", "command", "bolt", "gearshape", "wand.and.stars", "play", "stop",
        "folder", "doc", "doc.on.clipboard", "arrow.down.circle", "tray", "trash", "archivebox", "paperclip",
        "music.note", "headphones", "speaker.slash", "speaker.wave.2", "playpause", "mic", "video", "camera",
        "calendar", "clock", "timer", "alarm", "bell", "checkmark.circle", "list.bullet", "pencil",
        "globe", "safari", "link", "envelope", "message", "paperplane", "cloud", "wifi",
        "laptopcomputer", "display", "dock.rectangle", "camera.viewfinder", "keyboard", "printer", "externaldrive", "lock", "power", "arrow.clockwise",
        "star", "heart", "flag", "bookmark", "house", "sun.max", "moon", "cup.and.saucer"
    ].filter { isAvailable($0) }

    private static func isAvailable(_ name: String) -> Bool {
        !name.isEmpty && NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    static func resolved(_ name: String) -> String {
        isAvailable(name) ? name : CustomScript.defaultSymbol
    }

    static func matches(_ query: String, selected: String) -> [String] {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: " ", with: ".")
        var choices = suggestions
        if !choices.contains(selected), isAvailable(selected) { choices.insert(selected, at: 0) }
        guard !name.isEmpty else { return choices }
        // An exact name can select any installed SF Symbol, including ones outside the grid.
        var matches = choices.filter { $0 != name && $0.contains(name) }
        if isAvailable(name) { matches.insert(name, at: 0) }
        return matches
    }
}

struct ScriptSymbolPicker: View {
    @Binding var symbol: String
    @State private var showingPicker = false

    var body: some View {
        let current = ScriptSymbols.resolved(symbol)
        Button { showingPicker = true } label: {
            HStack(spacing: 5) {
                Image(systemName: current).frame(width: 19)
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel("Choose card icon")
        .accessibilityValue(current)
        .help("Choose an SF Symbol for this card")
        .popover(isPresented: $showingPicker) {
            ScriptSymbolGrid(selected: symbol) { name in
                symbol = name
                showingPicker = false
            }
        }
    }
}

private struct ScriptSymbolGrid: View {
    let selected: String
    let choose: (String) -> Void
    @State private var query = ""
    @State private var hovered: String?
    @FocusState private var searching: Bool

    var body: some View {
        let matches = ScriptSymbols.matches(query, selected: selected)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Card Icon").font(.headline)
                Spacer()
                Button("Reset") { choose(CustomScript.defaultSymbol) }
                    .buttonStyle(.link)
                    .disabled(selected == CustomScript.defaultSymbol)
            }
            TextField("Search or paste an SF Symbol name", text: $query)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .focused($searching)
                .onSubmit { if let first = matches.first { choose(first) } }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                    ForEach(matches, id: \.self) { name in
                        Button { choose(name) } label: {
                            Image(systemName: name)
                                .font(.system(size: 16))
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .background(name == selected ? Color.accentColor.opacity(0.2) : .clear,
                                            in: .rect(cornerRadius: 7))
                                .background(name == hovered ? Color.primary.opacity(0.08) : .clear,
                                            in: .rect(cornerRadius: 7))
                                .overlay {
                                    if name == selected {
                                        RoundedRectangle(cornerRadius: 7).strokeBorder(.tint)
                                    }
                                }
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .onHover { inside in
                            if inside { hovered = name }
                            else if hovered == name { hovered = nil }
                        }
                        .accessibilityLabel(name)
                        .accessibilityAddTraits(name == selected ? .isSelected : [])
                        .help(name)
                    }
                }
            }
            .frame(height: 248)
            .overlay {
                if matches.isEmpty {
                    ContentUnavailableView("No matching icons", systemImage: "magnifyingglass",
                                           description: Text("Try an exact symbol name, like star.fill."))
                }
            }
        }
        .frame(width: 300)
        .padding(14)
        .onAppear { searching = true }
    }
}
