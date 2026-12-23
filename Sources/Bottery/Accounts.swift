import SwiftUI
import Quota
import UniformTypeIdentifiers

private struct AccountDrop: DropDelegate {
    static let type = UTType(exportedAs: "nu.4z.bottery.account", conformingTo: .data)
    static let rowHeight: CGFloat = 40
    static let edgeInset: CGFloat = 4
    let count: Int
    @Binding var insertion: Int?
    let move: (Int) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [Self.type])
    }

    private func destination(_ info: DropInfo) -> Int {
        let row = (info.location.y - Self.edgeInset) / Self.rowHeight
        return min(count, max(0, Int(row.rounded())))
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let offset = destination(info)
        if insertion != offset { insertion = offset }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { insertion = nil }

    func performDrop(info: DropInfo) -> Bool {
        insertion = nil
        return move(destination(info))
    }
}

struct Accounts: View {
    @ObservedObject var monitor: Monitor
    @State private var provider: Provider?
    @State private var message = ""
    @State private var hoveredAccount: UUID?
    @State private var insertion: Int?
    @State private var draggedAccount: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !monitor.accounts.isEmpty {
                VStack(spacing: 4) {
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

    private var accountRows: some View {
        let count = monitor.accounts.count
        let scrollerWidth: CGFloat = count > 4 ? 14 : 0
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(monitor.accounts) { account in
                    HStack {
                        if count > 1 {
                            accountLabel(account)
                                .onDrag { beginDrag(account) } preview: {
                                    Text(account.displayName).fontWeight(.medium).lineLimit(1)
                                        .frame(maxWidth: 240)
                                        .fixedSize()
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(.regularMaterial, in: Capsule())
                                }
                        } else {
                            accountLabel(account)
                        }
                        Button("Remove", systemImage: "minus.circle") { remove(account) }
                            .labelStyle(.iconOnly).buttonStyle(.bordered).help("Remove from Bottery")
                    }
                    .frame(height: AccountDrop.rowHeight)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hoveredAccount = account.id }
                        else if hoveredAccount == account.id { hoveredAccount = nil }
                    }
                }
            }
            .overlay(alignment: .top) {
                if let insertion {
                    HStack(spacing: 0) {
                        Circle().strokeBorder(lineWidth: 1.5).frame(width: 6, height: 6)
                        Rectangle().frame(height: 1.5)
                        Circle().strokeBorder(lineWidth: 1.5).frame(width: 6, height: 6)
                    }
                    .foregroundStyle(Color.accentColor)
                    .offset(y: CGFloat(insertion) * AccountDrop.rowHeight - 3)
                    .allowsHitTesting(false)
                }
            }
            .padding(.vertical, AccountDrop.edgeInset)
            .contentShape(Rectangle())
            .onDrop(of: [.data], delegate: AccountDrop(count: count, insertion: $insertion, move: move))
            .padding(.trailing, scrollerWidth)
        }
        .padding(.trailing, -scrollerWidth)
        .frame(height: CGFloat(min(4, count)) * AccountDrop.rowHeight + 2 * AccountDrop.edgeInset)
    }

    private func accountLabel(_ account: Account) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(account.displayName).bold().lineLimit(1).help(account.displayName)
                Text(account.path).font(.caption).lineLimit(1).truncationMode(.middle).help(account.path)
            }
            Spacer(minLength: 0)
            if monitor.accounts.count > 1 {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 24)
                    .opacity(hoveredAccount == account.id && insertion == nil ? 1 : 0)
                    .help("Drag to reorder accounts")
            }
        }
        .contentShape(Rectangle())
    }

    private func beginDrag(_ account: Account) -> NSItemProvider {
        hoveredAccount = nil
        draggedAccount = account.id
        let provider = NSItemProvider()
        // macOS needs a standard pasteboard type to start drop tracking for an app-local type.
        for type in [UTType.data, AccountDrop.type] {
            provider.registerDataRepresentation(for: type, visibility: .ownProcess) { completion in
                completion(Data(), nil)
                return nil
            }
        }
        return provider
    }

    private func move(to destination: Int) -> Bool {
        defer { draggedAccount = nil }
        guard let index = monitor.accounts.firstIndex(where: { $0.id == draggedAccount }) else { return false }
        do {
            try monitor.moveAccounts(fromOffsets: [index], toOffset: destination)
            message = ""
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    private func remove(_ account: Account) {
        do {
            try monitor.remove(account)
            message = ""
        } catch { message = error.localizedDescription }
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
