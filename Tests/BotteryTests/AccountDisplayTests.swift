import Testing
import Quota
@testable import Bottery

@Test func matchingAccountLabelIsOmittedWithoutRenamingTheAccount() {
    let account = Account(provider: .claude, name: "  claude ", path: "~/.claude")
    #expect(account.displayLabel == nil)
    #expect(account.displayName == "Claude")
    #expect(account.name == "  claude ")
}

@Test func labelStartingWithTheProviderNameStillDistinguishesTheProfile() {
    let account = Account(provider: .claude, name: "Claude 2", path: "~/.claude-work")
    #expect(account.displayLabel == "Claude 2")
    #expect(account.displayName == "Claude · Claude 2")
}
