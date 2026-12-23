import SwiftUI
import Quota
import UniformTypeIdentifiers

struct AccountDropLayout {
    let rows: [CGRect]

    func destination(at y: CGFloat) -> Int {
        rows.firstIndex { y < $0.midY } ?? rows.count
    }

    func indicatorCenter(at index: Int) -> CGFloat? {
        guard let first = rows.first, let last = rows.last, (0...rows.count).contains(index) else { return nil }
        if index == 0 { return first.minY + 4 }
        if index == rows.count { return last.maxY - 4 }
        return (rows[index - 1].maxY + rows[index].minY) / 2
    }
}

private struct AccountFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct AccountDrop: DropDelegate {
    static let type = UTType(exportedAs: "nu.4z.bottery.account", conformingTo: .data)
    let layout: AccountDropLayout
    @Binding var insertion: Int?
    let move: (Int) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [Self.type])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let offset = layout.destination(at: info.location.y)
        if insertion != offset { insertion = offset }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { insertion = nil }

    func performDrop(info: DropInfo) -> Bool {
        insertion = nil
        return move(layout.destination(at: info.location.y))
    }
}

struct ReorderableAccounts<Row: View>: View {
    @ObservedObject var monitor: Monitor
    @ViewBuilder let row: (Account) -> Row
    @Namespace private var space
    @State private var frames: [UUID: CGRect] = [:]
    @State private var draggedAccount: UUID?
    @State private var insertion: Int?
    @State private var moveError: String?

    var body: some View {
        let layout = AccountDropLayout(rows: monitor.accounts.compactMap { frames[$0.id] })
        VStack(alignment: .leading, spacing: 0) {
            ForEach(monitor.accounts) { account in
                if account.id != monitor.accounts.first?.id { Divider() }
                let content = row(account)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                if monitor.accounts.count > 1 {
                    content
                        .background {
                            GeometryReader { proxy in
                                Color.clear.preference(key: AccountFrames.self, value: [account.id: proxy.frame(in: .named(space))])
                            }
                        }
                        .onDrag { beginDrag(account) } preview: {
                            AccountTitle(account: account).fontWeight(.medium)
                                .frame(maxWidth: 240)
                                .fixedSize()
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(.regularMaterial, in: Capsule())
                        }
                } else {
                    content
                }
            }
        }
        .coordinateSpace(name: space)
        .onPreferenceChange(AccountFrames.self) { frames = $0 }
        .overlay(alignment: .top) {
            if let insertion, let y = layout.indicatorCenter(at: insertion) {
                HStack(spacing: 0) {
                    Circle().strokeBorder(lineWidth: 1.5).frame(width: 6, height: 6)
                    Rectangle().frame(height: 1.5)
                    Circle().strokeBorder(lineWidth: 1.5).frame(width: 6, height: 6)
                }
                .foregroundStyle(Color.accentColor)
                .offset(y: y - 3)
                .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.data], delegate: AccountDrop(layout: layout, insertion: $insertion, move: move))
        if let moveError {
            Text(moveError).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func beginDrag(_ account: Account) -> NSItemProvider {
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
            moveError = nil
            return true
        } catch {
            moveError = error.localizedDescription
            return false
        }
    }
}

struct AccountTitle: View {
    let account: Account

    var body: some View {
        HStack(spacing: 5) {
            ProviderLogo(provider: account.provider)
            Text(account.displayName).lineLimit(1)
        }
    }
}
