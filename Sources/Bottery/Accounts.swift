import SwiftUI
import Quota

struct Accounts: View {
    @ObservedObject var monitor: Monitor
    @State private var draft = Account(provider: .claude, name: "", path: Provider.claude.location)
    @State private var message = ""
    @State private var matches: [String] = []
    @State private var searching = false
    @State private var confirming: Account?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(monitor.accounts) { account in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(account.provider.rawValue + " · " + account.name).bold()
                                Text(account.path).font(.caption).lineLimit(1).truncationMode(.middle).help(account.path)
                            }
                            Spacer()
                            if account.provider == .custom {
                                Button("Browse…") { choose(for: account) }
                                    .help("Choose the usage file again")
                            }
                            if account.provider == .claude {
                                Menu("Options") {
                                    Button(account.pollsClaude ? "Turn off automatic refresh" : "Turn on automatic refresh") {
                                        do { try monitor.toggleAutoRefresh(account) }
                                        catch { message = error.localizedDescription }
                                    }
                                    Button(account.capturingClaude ? "Disable status line…" : "Enable status line…") {
                                        confirming = account
                                    }
                                }
                                .fixedSize()
                            }
                            Button("Remove", systemImage: "minus.circle") { remove(account) }
                                .labelStyle(.iconOnly).help("Remove from Bottery")
                        }
                    }
                }
            }.frame(height: min(150, CGFloat(monitor.accounts.count * 50)))
            Divider()
            Text("Add account").font(.headline)
            Picker("Provider", selection: $draft.provider) {
                ForEach(Provider.allCases, id: \.self) { Text($0.rawValue) }
            }.labelsHidden().pickerStyle(.segmented)
                .onChange(of: draft.provider) { _, provider in
                    draft.path = provider.location
                    draft.fileBookmark = nil
                    clearSearch()
                }
            TextField("Account label", text: $draft.name)
            profilePath
            Text(draft.provider.instructions).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !message.isEmpty { Text(message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            Button("Add account") { add() }.disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty || draft.path.isEmpty)
        }
        .alert("Change Claude Code status line?", isPresented: Binding(get: { confirming != nil }, set: {
            if !$0 { confirming = nil }
        }), presenting: confirming) { account in
            Button("Cancel", role: .cancel) {}
            Button(account.capturingClaude ? "Disable" : "Enable") {
                do {
                    try monitor.toggleClaude(account, executable: Bundle.main.executableURL!)
                    message = "Restart interactive Claude Code sessions to apply the status line change."
                } catch { message = error.localizedDescription }
            }
        } message: { account in
            if account.sharesClaudeCapture(in: monitor.accounts) {
                Text("Only status line updates for \(account.name) change. The shared command stays in place for other profiles.")
            } else {
                Text("Updates \(account.path)/settings.json. Bottery passes input to your existing command and saves only usage limits in this profile. Disable to restore the command.")
            }
        }
    }

    @ViewBuilder private var profilePath: some View {
        HStack {
            TextField("Profile path", text: Binding(get: { draft.path }, set: {
                clearSearch()
                draft.path = $0
                draft.fileBookmark = nil
            })).help(draft.path)
            #if BOTTERY_SANDBOX
            .disabled(draft.provider == .custom)
            #endif
            if draft.provider != .custom {
                Button(searching ? "Finding…" : "Find") {
                    clearSearch()
                    searching = true
                }
                .disabled(searching)
                .help("Look for local profiles in common folders")
                .task(id: searching) {
                    if searching { await findProfiles() }
                }
            }
            Button("Browse…") { choose() }
        }
        if matches.count == 1 {
            Label("Found \(draft.path)", systemImage: "checkmark.circle")
                .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
        if matches.count > 1 {
            Menu("Choose a profile (\(matches.count) found)") {
                ForEach(matches, id: \.self) { path in
                    Button(path) { draft.path = path }
                }
            }
        }
    }

    private func clearSearch() {
        searching = false
        matches = []
        message = ""
    }

    private func findProfiles() async {
        let provider = draft.provider
        let folders = await Task.detached(priority: .userInitiated) { provider.profiles() }.value
        guard !Task.isCancelled, searching, draft.provider == provider else { return }
        searching = false
        let connected = Set(monitor.accounts.map { $0.url.path })
        matches = folders.filter { !connected.contains($0.path) }.map { ($0.path as NSString).abbreviatingWithTildeInPath }
        guard let first = matches.first else {
            message = folders.isEmpty ? "No profiles found. Choose a folder with Browse." :
                "All profiles found are already connected. Use Browse for another folder."
            return
        }
        draft.path = first
    }

    private func choose(for existing: Account? = nil) {
        var selection = existing ?? draft
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.canChooseDirectories = selection.provider != .custom
        panel.canChooseFiles = selection.provider == .custom
        guard panel.runModal() == .OK, let file = panel.url else { return }
        defer { file.stopAccessingSecurityScopedResource() }
        clearSearch()
        selection.path = file.standardizedFileURL.resolvingSymlinksInPath().path
        do {
            #if BOTTERY_SANDBOX
            if selection.provider == .custom {
                selection.fileBookmark = try UsageFile.bookmark(for: file)
            }
            #endif
            guard let existing else {
                draft = selection
                return
            }
            guard let index = monitor.accounts.firstIndex(where: { $0.id == existing.id }),
                  !isDuplicate(selection) else { return }
            var updated = monitor.accounts
            updated[index] = selection
            try monitor.save(updated)
        } catch { message = error.localizedDescription }
    }

    private func isDuplicate(_ selection: Account) -> Bool {
        guard monitor.accounts.contains(where: { $0.id != selection.id && $0.url.path == selection.url.path })
        else { return false }
        message = "This profile is already connected."
        return true
    }

    private func add() {
        guard draft.hasValidLocation else {
            message = "Choose an existing profile folder or usage file."
            return
        }
        guard !isDuplicate(draft) else { return }
        do {
            draft.claudeEnabled = draft.provider == .claude ? false : nil
            draft.claudeAutoRefresh = draft.provider == .claude ? true : nil
            try monitor.save(monitor.accounts + [draft])
            clearSearch()
            message = ""
            draft.id = UUID()
            draft.name = ""
        } catch { message = error.localizedDescription }
    }

    private func remove(_ account: Account) {
        if account.capturingClaude {
            message = "Disable the status line before removing this account."
            return
        }
        do {
            try monitor.save(monitor.accounts.filter { $0.id != account.id })
            clearSearch()
        } catch { message = error.localizedDescription }
    }
}
