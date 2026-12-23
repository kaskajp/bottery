import SwiftUI
import Quota

struct Accounts: View {
    @ObservedObject var monitor: Monitor
    @State private var provider: Provider?
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !monitor.accounts.isEmpty {
                VStack(spacing: 0) {
                    accountRows
                    Divider()
                }
            }
            if !message.isEmpty {
                Text(message).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Menu {
                    ForEach(Provider.allCases, id: \.self) { choice in
                        Button(choice.rawValue) {
                            message = ""
                            provider = choice
                        }
                    }
                } label: {
                    if let provider {
                        Text(provider.rawValue)
                    } else {
                        Label("Add account", systemImage: "plus")
                    }
                }
                .fixedSize()
                Spacer()
                if provider != nil {
                    Button("Cancel") { provider = nil }.buttonStyle(.borderless)
                }
            }
            if let provider {
                AddAccount(monitor: monitor, provider: provider) { self.provider = nil }
                    .id(provider)
            } else if let setupError = monitor.setupError {
                Text(setupError)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var accountRows: some View {
        let rows = ReorderableAccounts(monitor: monitor) { account in
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    AccountTitle(account: account).bold().help(account.displayName)
                    Text(account.path).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).help(account.path)
                }
                Spacer(minLength: 0)
                RemoveAccountButton { remove(account) }
                    .offset(x: 2)
            }
        }
        if monitor.accounts.count > 4 {
            ScrollView { rows.padding(.trailing, 14) }
                .padding(.trailing, -14)
                .frame(height: 224)
        } else {
            rows
        }
    }

    private func remove(_ account: Account) {
        do {
            try monitor.remove(account)
            message = ""
        } catch { message = error.localizedDescription }
    }
}

private struct RemoveAccountButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label("Remove", systemImage: "minus.circle")
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 24)
                .background(Color.primary.opacity(hovering ? 0.1 : 0), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Remove from Bottery")
    }
}

private struct AddAccount: View {
    @ObservedObject var monitor: Monitor
    let provider: Provider
    let finish: () -> Void
    @State private var folders: [URL]?
    @State private var chosenPath: String?
    @State private var editingPath = false
    @FocusState private var pathFocused: Bool
    @State private var pending: Account?
    @State private var showProgress = false
    @State private var error = ""

    private var pathPrompt: String {
        guard chosenPath == nil else { return "Enter folder path" }
        guard let folders else { return "Looking for profiles…" }
        if folders.isEmpty { return "No \(provider.rawValue) profile found. Enter path…" }
        return "All profiles added. Enter another path…"
    }

    var body: some View {
        let connected = Set(monitor.accounts.map { $0.url.path })
        let matches = (folders ?? []).filter { !connected.contains($0.path) }
            .map { ($0.path as NSString).abbreviatingWithTildeInPath }
        let path = chosenPath ?? matches.first ?? ""
        HStack(spacing: 6) {
            Button(action: choose) {
                Image(systemName: "folder")
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
                    .opacity(showProgress ? 0 : 1)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Choose folder")
            .help("Choose folder…")
            .overlay {
                if showProgress {
                    ProgressView("Checking limits").labelsHidden().controlSize(.small)
                }
            }
            if editingPath {
                TextField("Enter folder path", text: Binding(
                    get: { chosenPath ?? path },
                    set: { chosenPath = $0 }
                ))
                .textFieldStyle(.plain)
                .focused($pathFocused)
                .task {
                    await Task.yield()
                    pathFocused = true
                }
                .onChange(of: pathFocused) { _, active in
                    if !active { editingPath = false }
                }
                .accessibilityLabel("Profile folder path")
                .onSubmit { add(chosenPath ?? path) }
            } else {
                Button { editingPath = true } label: {
                    Text(path.isEmpty ? pathPrompt : path)
                        .foregroundStyle(path.isEmpty ? .secondary : .primary)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit folder path")
                .accessibilityValue(path.isEmpty ? pathPrompt : path)
                .help(path.isEmpty ? "Enter a folder path" : "Click to edit \(path)")
            }
            if matches.count > 1 {
                Menu {
                    ForEach(matches, id: \.self) { match in
                        Button(match) {
                            editingPath = false
                            chosenPath = match
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Detected profiles")
                .help("Choose a detected profile")
            }
            Button("Add") { add(path) }
                .fixedSize()
                .keyboardShortcut(.defaultAction)
                .disabled(path.isEmpty)
                .popover(isPresented: Binding(get: { !error.isEmpty }, set: {
                    if !$0 { error = "" }
                }), arrowEdge: .top) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange).accessibilityHidden(true)
                        Text(error)
                    }
                    .font(.callout)
                    .frame(maxWidth: 216, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                }
        }
        .onChange(of: chosenPath) { error = "" }
        .onChange(of: editingPath) { _, editing in
            if editing { error = "" }
        }
        .disabled(pending != nil)
        .task {
            guard folders == nil else { return }
            let found = await Task.detached(priority: .userInitiated) { [provider] in provider.profiles() }.value
            if !Task.isCancelled { folders = found }
        }
        .task(id: pending?.id) {
            guard let account = pending else { return }
            let progress = Task {
                try await Task.sleep(for: .seconds(1))
                showProgress = true
            }
            defer {
                progress.cancel()
                showProgress = false
                pending = nil
            }
            error = ""
            do {
                try await monitor.add(account)
                finish()
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func add(_ path: String) {
        guard !path.isEmpty, pending == nil else { return }
        pending = Account(provider: provider, name: "", path: path)
    }

    private func choose() {
        editingPath = false
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        // The nonactivating dropdown can be key while another app still owns keyboard focus.
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        defer { folder.stopAccessingSecurityScopedResource() }
        chosenPath = (folder.standardizedFileURL.resolvingSymlinksInPath().path as NSString).abbreviatingWithTildeInPath
    }
}
