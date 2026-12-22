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
        installEditMenu()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.image = menuBarIcon()
        item.button?.imagePosition = .imageLeft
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
            robot.appendRect(NSRect(x: 1, y: 2, width: 14, height: 2))
            robot.appendRect(NSRect(x: 0, y: 4, width: 16, height: 7))
            robot.appendRect(NSRect(x: 2, y: 11, width: 12, height: 2))
            robot.appendRect(NSRect(x: 3, y: 5, width: 10, height: 5))
            robot.appendRect(NSRect(x: 5, y: 6, width: 2, height: 3))
            robot.appendRect(NSRect(x: 9, y: 6, width: 2, height: 3))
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
        item.button?.title = monitor.title
        item.button?.setAccessibilityLabel("Bottery, \(monitor.title) remaining")
    }

    @objc private func toggle() {
        guard let button = item.button, let window = button.window, let screen = window.screen else { return }
        if dropdown.isVisible {
            dropdown.orderOut(nil)
            return
        }
        dropdown.show(below: window, on: screen)
    }

    @objc private func wake() {
        Task { await monitor.refresh() }
    }
}

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    @State private var managing = false
    @State private var listHeight: CGFloat = 360
    @State private var hoveredPin: String?
    @FocusState private var focusedPin: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().padding(.horizontal, 16)
            if managing {
                Accounts(monitor: monitor).padding(16)
            } else {
                summary
                if !monitor.accounts.isEmpty {
                    accountList
                }
                Divider().padding(.horizontal, 16)
                footer
            }
        }
        .frame(width: 358)
        .fixedSize()
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.none).frame(width: 24, height: 24)
                .accessibilityHidden(true)
            Text("Bottery").font(.headline)
            Spacer()
            if managing {
                Button("Done") { managing = false }
            } else {
                Button { Task { await monitor.refresh() } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 22, height: 22).offset(y: -1)
                }
                .disabled(monitor.refreshing).accessibilityLabel("Refresh usage").help("Refresh usage")
                Button { managing = true } label: {
                    Image(systemName: "person.crop.circle.badge.plus").frame(width: 22, height: 22)
                }
                .accessibilityLabel("Manage accounts").help("Manage accounts")
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 15).frame(height: 44)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                HStack(spacing: 8) {
                    Text(monitor.balanceLabel()).font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text("left overall").foregroundStyle(.secondary)
                    Spacer()
                }
                .contentShape(Rectangle())
                .help(monitor.balanceHelp())
                pin("", title: "Show combined usage in menu bar")
            }
            .contentShape(Rectangle())
            .onHover { trackPin("", hovering: $0) }
            let count = monitor.readings.count
            if monitor.accounts.isEmpty {
                Text("Add a profile to see your remaining usage.").foregroundStyle(.secondary)
            } else if count < monitor.accounts.count {
                Text("* \(count) of \(monitor.accounts.count) accounts reporting").foregroundStyle(.orange)
            }
            if monitor.readings.values.contains(where: \.isLastKnown) {
                Text("Includes last reported Claude limits").foregroundStyle(.secondary)
            }
        }
        .font(.callout).padding(.horizontal, 16).padding(.vertical, 9)
    }

    private var accountList: some View {
        ScrollView {
            VStack(spacing: 0) {
                if !monitor.durations.isEmpty,
                   monitor.durations.count > 1 || monitor.accounts.count > 1 || Int(monitor.pinned) != nil {
                    durationSummary.padding(.bottom, 9)
                }
                ForEach(monitor.accounts) { account in
                    Divider()
                    accountRow(account)
                }
            }
            .padding(.horizontal, 16)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { listHeight = $0 }
        }
        .frame(height: min(listHeight, 390))
        .scrollBounceBehavior(.basedOnSize)
    }

    private var durationSummary: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(monitor.durations, id: \.self) { minutes in
                HStack(spacing: 0) {
                    Text(Window.name(for: minutes))
                    Spacer(minLength: 4)
                    pin(String(minutes), title: "Pin \(Window.name(for: minutes)) average")
                    Text(monitor.balanceLabel(minutes: minutes)).monospacedDigit().bold()
                }
                .contentShape(Rectangle())
                .help(monitor.balanceHelp(minutes: minutes))
                .onHover { trackPin(String(minutes), hovering: $0) }
            }
        }
    }

    private func accountRow(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(account.provider.rawValue).fontWeight(.semibold)
                Text(account.name).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                pin(account.id.uuidString, title: "Show \(account.name) in menu bar")
            }
            if let reading = monitor.readings[account.id] {
                let age = reading.updated.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
                let update = reading.isLastKnown ? "Last reported \(age)" : "Updated \(age)"
                ForEach(Array(reading.windows.enumerated()), id: \.offset) { _, window in
                    VStack(spacing: 3) {
                        HStack(spacing: 8) {
                            Text(window.name)
                            Spacer()
                            if let reset = window.reset {
                                TimelineView(.everyMinute) { context in
                                    Text(window.resetCountdown(at: context.date) ?? "")
                                        .monospacedDigit().foregroundStyle(.secondary)
                                }
                                .help(reset.formatted(date: .complete, time: .shortened))
                            }
                            Text(percent(window.remaining))
                                .monospacedDigit().fontWeight(.medium)
                                .frame(minWidth: 36, alignment: .trailing)
                        }.font(.callout)
                        ProgressView(value: window.remaining, total: 100)
                            .tint(window.remaining <= 15 ? .orange : .accentColor)
                            .accessibilityLabel("\(window.name) remaining")
                            .contentShape(Rectangle())
                            .help(update)
                    }
                }
            } else {
                Text(monitor.errors[account.id] ?? "Checking usage…").font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onHover { trackPin(account.id.uuidString, hovering: $0) }
    }

    private func trackPin(_ id: String, hovering: Bool) {
        if hovering { hoveredPin = id }
        else if hoveredPin == id { hoveredPin = nil }
    }

    private func pin(_ id: String, title: String) -> some View {
        let selected = monitor.pinned == id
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

    private var footer: some View {
        VStack(spacing: 0) {
            MenuAction(title: "Manage accounts…", key: ",") { managing = true }
            MenuAction(title: "Quit Bottery", key: "q") { NSApp.terminate(nil) }
        }.padding(6)
    }
}

private struct MenuAction: View {
    let title: String
    let key: Character
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text("⌘" + key.uppercased()).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.horizontal, 10).frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(key))
        .foregroundStyle(hovering ? Color(nsColor: .selectedMenuItemTextColor) : .primary)
        .background(hovering ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 9))
        .onHover { hovering = $0 }
    }
}
