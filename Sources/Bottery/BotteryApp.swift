import Combine
import SwiftUI
import Quota

@MainActor
final class BotteryApp: NSObject, NSApplicationDelegate {
    private let monitor = Monitor()
    private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var dropdown = Dropdown(monitor: monitor)
    private var updates: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DIRECT_DOWNLOAD
        AppUpdates.shared.start()
        #endif
        monitor.start()
        installEditMenu()
        configureStatusItem()
        item.button?.image = menuBarIcon()
        updateTitle()
        updates = monitor.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            self?.updateTitle()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil
        )
    }

    private func menuBarIcon() -> NSImage {
        let icon = NSImage(size: NSSize(width: 17, height: 16), flipped: true) { _ in
            let robot = NSBezierPath()
            robot.windingRule = .evenOdd
            robot.appendRect(NSRect(x: 1, y: 1, width: 14, height: 2))
            robot.appendRect(NSRect(x: 0, y: 3, width: 16, height: 10))
            robot.appendRect(NSRect(x: 2, y: 13, width: 12, height: 2))
            robot.appendRect(NSRect(x: 3, y: 4, width: 10, height: 8))
            robot.appendRect(NSRect(x: 5, y: 6, width: 2, height: 4))
            robot.appendRect(NSRect(x: 9, y: 6, width: 2, height: 4))
            NSColor.black.setFill()
            robot.fill()
            return true
        }
        icon.isTemplate = true
        return icon
    }

    private func installEditMenu() {
        let menu = NSMenu()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu
    }

    private func updateTitle() {
        let title = monitor.title
        item.button?.title = title
        item.button?.imagePosition = title.isEmpty ? .imageOnly : .imageLeft
        item.button?.setAccessibilityLabel(title.isEmpty ? "Bottery, no accounts" : "Bottery, \(title) remaining")
    }

    private func configureStatusItem() {
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            item.expandedInterfaceDelegate = self
            return
        }
        #endif
        item.button?.target = self
        item.button?.action = #selector(toggle)
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if dropdown.isVisible {
            dropdown.orderOut(nil)
            return
        }
        dropdown.show(below: button, togglesOnMouseUp: true) { [weak button] in button?.highlight(false) }
        // AppKit clears the pressed highlight when the status item action returns.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.dropdown.isVisible else { return }
            self.item.button?.highlight(true)
        }
        Task { await monitor.refresh(.dropdownOpened) }
    }

    @objc private func wake() {
        Task { await monitor.refresh() }
    }
}

#if compiler(>=6.4)
@available(macOS 27, *)
extension BotteryApp: @MainActor NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        guard let button = statusItem.button else { return session.cancel() }
        dropdown.show(below: button) { [weak statusItem] in statusItem?.expandedInterfaceSession?.cancel() }
        Task { await monitor.refresh(.dropdownOpened) }
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        if dropdown.isVisible { dropdown.orderOut(nil) }
    }
}
#endif

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    let openings: PassthroughSubject<Void, Never>
    #if DIRECT_DOWNLOAD
    @ObservedObject private var appUpdates = AppUpdates.shared
    @State private var updateBounce = false
    #endif
    @State private var managing = false
    @State private var hoveredPin: String?
    @FocusState private var focusedPin: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if managing || monitor.accounts.isEmpty {
                Accounts(monitor: monitor)
                    .padding([.horizontal, .bottom], 16)
                    .padding(.top, monitor.accounts.isEmpty ? 16 : 0)
            } else {
                accountList(monitor.pins).padding(.bottom, 5)
            }
        }
        .frame(width: 358)
        .fixedSize()
        .onChange(of: monitor.accounts.isEmpty) { _, empty in
            if empty { managing = false }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let logo = NSImage(named: "icon"), let website = URL(string: "https://bottery.4z.nu") {
                Link(destination: website) {
                    Image(nsImage: logo)
                        .renderingMode(.original)
                        .resizable()
                        .frame(width: 20, height: 20)
                        .padding(2)
                }
                .accessibilityLabel("Bottery website")
                #if DIRECT_DOWNLOAD
                .help("Open bottery.4z.nu · Right-click for updates")
                .contextMenu {
                    Button("Check for Updates…", action: appUpdates.check)
                    Toggle("Automatically Check for Updates", isOn: $appUpdates.automatic)
                }
                #else
                .help("Open bottery.4z.nu")
                #endif
            }
            Spacer()
            if !managing, !monitor.accounts.isEmpty, let warning = monitor.reportingWarning {
                ReportingWarningButton(message: warning)
            }
            #if DIRECT_DOWNLOAD
            if appUpdates.available {
                Button(action: appUpdates.check) {
                    Image(systemName: "arrow.up.circle")
                        .symbolEffect(.bounce.up, value: updateBounce)
                        .frame(width: 22, height: 22)
                        .onReceive(openings) {
                            if !reduceMotion { updateBounce.toggle() }
                        }
                }
                .accessibilityLabel("Update available")
                .help("Review available update")
            }
            #endif
            if managing {
                Button { managing = false } label: {
                    Text("Done").padding(.horizontal, 5)
                }
            } else if !monitor.accounts.isEmpty {
                Button { managing = true } label: {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .offset(y: 0.5)
                        .frame(width: 22, height: 22)
                }
                .keyboardShortcut(",")
                .accessibilityLabel("Manage accounts").help("Manage accounts (⌘,)")
            }
            Button { NSApp.terminate(nil) } label: {
                Image(systemName: "power").frame(width: 22, height: 22)
            }
            .keyboardShortcut("q")
            .accessibilityLabel("Quit Bottery").help("Quit Bottery (⌘Q)")
        }
        .buttonStyle(HeaderButtonStyle())
        .padding(.horizontal, 15).frame(height: 44)
    }

    private func accountList(_ pins: MenuBarPins) -> some View {
        let rows = VStack(alignment: .leading, spacing: 0) {
            if !pins.combined.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "square.stack.3d.up")
                            .resizable().scaledToFit()
                            .frame(width: 14, height: 14)
                            .accessibilityHidden(true)
                        Text("Combined").fontWeight(.semibold)
                    }
                    ForEach(pins.combined) { limit in
                        let help = monitor.balanceHelp(minutes: limit.minutes)
                        limitRow(limit, owner: "Combined", help: help, pins: pins)
                            .help(help)
                    }
                }
                .padding(.vertical, 9)
                Divider()
            }
            ReorderableAccounts(monitor: monitor) { account in
                VStack(alignment: .leading, spacing: 6) {
                    AccountHeading(account: account) { try monitor.rename(account.id, to: $0) }
                    if let reading = monitor.readings[account.id] {
                        if reading.isLastKnown {
                            Text("Last reported Claude limits").font(.callout).foregroundStyle(.secondary)
                        }
                        let age = reading.updated.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
                        let update = reading.isLastKnown ? "Last reported \(age)" : "Updated \(age)"
                        ForEach(pins.individual[account.id] ?? []) { limit in
                            limitRow(limit, owner: account.displayName, help: update, pins: pins)
                        }
                    } else {
                        Text(monitor.errors[account.id] ?? "Checking usage…").font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        return ViewThatFits(in: .vertical) {
            rows.fixedSize(horizontal: false, vertical: true)
            ScrollView { rows }.frame(height: 440)
        }
        .frame(maxHeight: 440)
    }

    private func limitRow(
        _ limit: MenuBarPins.Limit, owner: String, help: String, pins: MenuBarPins
    ) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    Text(limit.name)
                    if pins.canSwitch {
                        pinButton(limit.id, title: "Show \(owner) · \(limit.name) in menu bar", selected: pins.selected?.id == limit.id)
                    }
                }
                Spacer()
                if let window = limit.source, let reset = window.reset {
                    TimelineView(.everyMinute) { context in
                        if let countdown = window.resetCountdown(at: context.date) {
                            let pending = reset > context.date
                            HStack(spacing: 4) {
                                Text(countdown).monospacedDigit()
                                if pending {
                                    if #available(macOS 15, *) {
                                        Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                                    } else {
                                        Image(systemName: "clock.arrow.circlepath")
                                    }
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(pending ? "Resets in \(countdown)" : countdown)
                        }
                    }
                    .foregroundStyle(.secondary)
                    .help("Next reset: \(reset.formatted(date: .complete, time: .shortened))")
                }
                Text(percent(limit.remaining)).monospacedDigit().fontWeight(.medium)
                    .frame(minWidth: 36, alignment: .trailing)
            }.font(.callout)
            ProgressView(value: limit.remaining, total: 100)
                .tint(limit.remaining <= 15 ? .orange : .accentColor)
                .accessibilityLabel("\(owner) · \(limit.name) remaining")
                .contentShape(Rectangle())
                .help(help)
        }
        .contentShape(Rectangle())
        .onHover { trackPin(limit.id, hovering: $0) }
    }

    private func trackPin(_ id: String, hovering: Bool) {
        if hovering { hoveredPin = id }
        else if hoveredPin == id { hoveredPin = nil }
    }

    private func pinButton(_ id: String, title: String, selected: Bool) -> some View {
        let visible = selected || hoveredPin == id || focusedPin == id
        return Button { monitor.pinned = id } label: {
            Image(systemName: selected ? "pin.fill" : "pin")
                .offset(y: 1.5)
                .opacity(visible ? 1 : 0)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.12), value: visible)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .focused($focusedPin, equals: id)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(title)
    }
}

private struct HeaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Content(configuration: configuration)
    }

    private struct Content: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(Color.primary.opacity(hovering || configuration.isPressed ? 1 : 0.55))
                .frame(minHeight: 22)
                .contentShape(Rectangle())
                .background {
                    Capsule()
                        .fill(Color.primary.opacity(configuration.isPressed ? 0.18 : hovering ? 0.1 : 0))
                        .padding(-2)
                }
                .onHover { hovering = $0 }
        }
    }
}

struct ProviderLogo: View {
    let provider: Provider

    var body: some View {
        if let logo = NSImage(named: provider.rawValue) {
            Image(nsImage: logo)
                .renderingMode(.template)
                .resizable()
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
        }
    }
}

private struct AccountHeading: View {
    let account: Account
    let rename: (String) throws -> Void
    @State private var hovering = false
    @FocusState private var labelFocused: Bool
    @State private var editing = false
    @State private var draft = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    private var providerName: some View {
        HStack(spacing: 5) {
            ProviderLogo(provider: account.provider)
            Text(account.provider.rawValue).fontWeight(.semibold)
        }
        .fixedSize()
    }

    var body: some View {
        if editing {
            VStack(alignment: .leading) {
                HStack {
                    providerName
                    TextField("Account label", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .focused($focused)
                        .task {
                            await Task.yield()
                            focused = true
                        }
                        .onSubmit(save)
                        .onExitCommand { editing = false }
                        .onChange(of: focused) { _, active in
                            if !active && editing { save() }
                        }
                    Button("Save label", systemImage: "checkmark", action: save)
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                if let error {
                    Text(error).font(.callout).foregroundStyle(.orange)
                }
            }
        } else {
            Button {
                hovering = false
                draft = account.displayLabel ?? ""
                error = nil
                editing = true
            } label: {
                HStack {
                    providerName
                    if let label = account.displayLabel {
                        Text(label).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Image(systemName: "pencil")
                        .foregroundStyle(.secondary)
                        .opacity(hovering || labelFocused ? 1 : 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($labelFocused)
            .onHover { hovering = $0 }
            .accessibilityLabel("Edit label for \(account.displayName)")
            .help("Click to edit the account label")
        }
    }

    private func save() {
        do {
            try rename(draft)
            editing = false
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ReportingWarningButton: View {
    let message: String
    @State private var showingDetails = false

    var body: some View {
        Button { showingDetails.toggle() } label: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .frame(width: 22, height: 22)
        }
        .accessibilityLabel(message)
        .help(message)
        .popover(isPresented: $showingDetails, arrowEdge: .top) {
            Text(message)
                .frame(width: 224, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
    }
}
