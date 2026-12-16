import AppKit
import SwiftUI

struct ScriptsSettingsView: View {
    @Environment(DeckStore.self) private var store
    // Switching between cards should keep unfinished edits out of the live deck.
    @State private var drafts: [UUID: CustomScript] = [:]
    @State private var deleting: CustomScript?

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(store.scripts, selection: $store.selectedScriptID) { script in
                    HStack {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(script.title)
                                if script.isSpotlightEnabled {
                                    Text("dd \(script.alias)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .lineLimit(1)
                        } icon: {
                            Image(systemName: script.displaySymbol)
                        }
                        if drafts[script.id] != nil {
                            Circle().fill(.secondary).frame(width: 6, height: 6)
                                .accessibilityLabel("Unsaved changes")
                        }
                    }
                    .tag(script.id)
                }
                Divider()
                HStack {
                    Button("Add Custom Script", systemImage: "plus") {
                        store.editScript(store.addScript())
                    }
                    .help("Add Custom Script")
                    Button("Delete Script", systemImage: "minus") {
                        deleting = store.selectedScriptID.flatMap(store.script)
                    }
                    .help("Delete Script")
                    .disabled(store.selectedScriptID.map(store.runner.isRunning) ?? true)
                    Spacer()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(8)
            }
            .frame(width: 170)
            Divider()
            if let id = store.selectedScriptID, let script = store.script(id) {
                ScriptEditor(saved: script, draft: Binding(
                    get: { drafts[id] ?? script },
                    set: { drafts[id] = $0 == script ? nil : $0 }
                )) { updated in
                    if store.updateScript(updated) { drafts[id] = nil }
                }
                .id(id)
            } else {
                VStack(spacing: 12) {
                    Text(store.scripts.isEmpty ? "No custom scripts yet" : "Select a script")
                        .foregroundStyle(.secondary)
                    Button("Add Custom Script") { store.editScript(store.addScript()) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 680, height: 500)
        .onAppear {
            if store.selectedScriptID == nil { store.selectedScriptID = store.scripts.first?.id }
        }
        .alert("Delete \(deleting?.title ?? "script")?", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { script in
            Button("Delete", role: .destructive) {
                drafts[script.id] = nil
                store.deleteScript(script.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This will permanently delete the script and its card.")
        }
    }
}

private struct ScriptEditor: View {
    @Environment(DeckStore.self) private var store
    let saved: CustomScript
    @Binding var draft: CustomScript
    let save: (CustomScript) -> Void
    @State private var replacement: ScriptPreset?
    @State private var showingSetup = false

    var body: some View {
        let isDraft = draft != saved
        let isRunning = store.runner.isRunning(saved.id)
        let status = isDraft ? store.runner.draftStatus(for: draft) : store.runner.status[saved.id]
        let issue = store.aliasIssue(for: draft)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ScriptSymbolPicker(symbol: $draft.symbol)
                TextField("Custom Script", text: $draft.name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Script name")
                Menu("Choose Preset") {
                    ForEach(ScriptPreset.allCases) { preset in
                        Button(preset.rawValue, systemImage: preset.symbol) {
                            if draft.isConfigured { replacement = preset }
                            else { apply(preset) }
                        }
                    }
                }
                .fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 16) {
                    Toggle("Show in Deck", isOn: Binding(
                        get: { store.order.contains(.script(saved.id)) },
                        set: { shown in
                            if shown { store.show(.script(saved.id)) }
                            else { store.hide(.script(saved.id)) }
                        }
                    ))
                    Toggle("Spotlight & Shortcuts", isOn: $draft.isSpotlightEnabled)
                    Spacer()
                    Button("Set Up dd…") { showingSetup = true }
                        .buttonStyle(.link)
                        .popover(isPresented: $showingSetup) { setupInstructions }
                }
                if draft.isSpotlightEnabled || !draft.alias.isEmpty {
                    HStack {
                        Text("Alias")
                        Text("dd").font(.body.monospaced()).foregroundStyle(.secondary)
                        TextField("e.g. dock", text: $draft.alias)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Script alias")
                    }
                }
                if let issue {
                    Text(issue).font(.caption).foregroundStyle(.red)
                }
            }
            Divider()
            ScriptPromptSection()
            Text("AppleScript").font(.headline)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.source)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .padding(6)
                if draft.source.isEmpty {
                    Text("Choose a preset or paste your AppleScript here.")
                        .foregroundStyle(.secondary)
                        .padding(11)
                        .allowsHitTesting(false)
                }
            }
            .background(.background, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
            if let status {
                ScrollView {
                    Text(status.message)
                        .textSelection(.enabled)
                        .foregroundStyle(status.isError ? Color.red : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 48)
            } else {
                Text("Run executes the editor contents immediately. Only run scripts you trust.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Run", systemImage: "play.fill") { store.runner.run(draft, asDraft: isDraft) }
                    .disabled(!draft.isConfigured || isRunning)
                Spacer()
                Button("Revert") { draft = saved }
                    .disabled(!isDraft)
                Button("Save") { save(draft) }
                    .keyboardShortcut("s")
                    .buttonStyle(.borderedProminent)
                    .disabled(!isDraft || isRunning || issue != nil)
            }
        }
        .padding(16)
        .alert("Replace this script?", isPresented: Binding(
            get: { replacement != nil },
            set: { if !$0 { replacement = nil } }
        ), presenting: replacement) { preset in
            Button("Replace", role: .destructive) { apply(preset) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The preset will replace the code in the editor, including unsaved changes.")
        }
    }

    private var setupInstructions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Set Up Spotlight").font(.headline)
            Text("1. Enable Spotlight & Shortcuts, enter an alias, then save.")
            Text("2. Press ⌘ Space, then ⌘ 3. Find “Dropdeck Dispatch”.")
            Text("3. If the Quick Key isn’t dd, click the existing key or Add Quick Keys, type dd and press Return.")
            Text("4. Open Spotlight and type dd followed by a space and your alias. Select the script and press Return.")
            Text("Enabled scripts can run from Shortcuts and automations even when their cards are hidden.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 300, alignment: .leading)
        .padding()
    }

    private func apply(_ preset: ScriptPreset) {
        var updated = draft
        if !draft.isConfigured && draft.symbol == CustomScript.defaultSymbol {
            updated.symbol = preset.symbol
        }
        updated.name = preset.rawValue
        updated.source = preset.source
        if updated.alias.isEmpty && !store.scripts.contains(where: {
            $0.id != saved.id && $0.normalizedAlias == preset.suggestedAlias
        }) {
            updated.alias = preset.suggestedAlias
        }
        draft = updated
    }
}

/// The prompt is independent of the draft, even when opened from an existing script.
private struct ScriptPromptSection: View {
    private static let prompt = """
    Help me write an AppleScript for a Dropdeck card on macOS. First ask what I want my Mac to do and wait for my answer. Ask a follow-up question if anything essential is unclear. Only write the script. Do not run it or change anything on my Mac.

    Dropdeck runs the script on demand using /usr/bin/osascript with no arguments and a 60-second timeout. Dropdeck handles the card name and Spotlight alias separately.

    Prefer native AppleScript commands. Ask before using shell commands, UI scripting, or destructive operations. Describe any required permissions and side effects in short AppleScript comments. Return a brief result and report failures with a clear error.

    Once the task is clear, reply with one complete, self-contained AppleScript using straight quotes. Omit Markdown fences, headings, and explanations outside the script.
    """

    @State private var showingPreview = false
    @State private var copied = false
    @State private var copyFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Ask Your AI", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button("Preview") { showingPreview = true }
                    .buttonStyle(.link)
                    .accessibilityLabel("Preview AI prompt")
                    .popover(isPresented: $showingPreview) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("AppleScript Prompt").font(.headline)
                            Text(verbatim: Self.prompt)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            if copyFailed {
                                Text("Couldn’t copy. Select the text above and press ⌘C.")
                                    .foregroundStyle(.red)
                            }
                            HStack {
                                Text("Copies only the instructions above.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                copyButton
                            }
                        }
                        .frame(width: 400, alignment: .leading)
                        .padding()
                    }
                copyButton
            }
            Text("Paste the prompt into your AI chat, then describe the action you want.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = false
        }
    }

    private var copyButton: some View {
        Button(copied ? "Copied" : "Copy Prompt", systemImage: copied ? "checkmark" : "doc.on.doc") {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            copied = pasteboard.setString(Self.prompt, forType: .string)
            copyFailed = !copied
            showingPreview = copyFailed
        }
        .controlSize(.small)
        .help("Copy the instructions only, without your script or its output")
    }
}
