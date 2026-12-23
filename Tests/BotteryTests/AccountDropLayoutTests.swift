import Foundation
import Testing
@testable import Bottery

@Test func dropTargetsFollowEachAccountsHeightAndDividers() {
    let layout = AccountDropLayout(rows: [
        CGRect(x: 0, y: 0, width: 326, height: 80),
        CGRect(x: 0, y: 81, width: 326, height: 130),
        CGRect(x: 0, y: 212, width: 326, height: 54)
    ])

    #expect(layout.destination(at: 10) == 0)
    #expect(layout.destination(at: 45) == 1)
    #expect(layout.destination(at: 145) == 1)
    #expect(layout.destination(at: 147) == 2)
    #expect(layout.indicatorCenter(at: 2) == 211.5)
    #expect(layout.destination(at: 250) == 3)
}
