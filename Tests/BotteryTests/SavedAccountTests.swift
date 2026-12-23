import Foundation
import Quota
import Testing
@testable import Bottery

@Test func legacyFileAccountsDoNotHideSupportedProfiles() throws {
    let codex = Account(provider: .codex, name: "Work", path: "~/.codex-work")
    let claude = Account(provider: .claude, name: "Personal", path: "~/.claude")
    let data = Data(#"""
    [
        {"id":"\#(codex.id)","provider":"ChatGPT","name":"Work","path":"~/.codex-work"},
        {"id":"\#(UUID())","provider":"JSON file","name":"Test","path":"/tmp/test.json","fileBookmark":"AA=="},
        {"id":"\#(claude.id)","provider":"Claude","name":"Personal","path":"~/.claude","claudeEnabled":true,"claudeAutoRefresh":false}
    ]
    """#.utf8)
    #expect(try Account.decodeSaved(data) == [codex, claude])
}

@Test func fileOnlySetupLeavesNoAccounts() throws {
    let data = Data(#"[{"id":"\#(UUID())","provider":"JSON file","name":"Test","path":"/tmp/test.json"}]"#.utf8)
    #expect(try Account.decodeSaved(data).isEmpty)
}
