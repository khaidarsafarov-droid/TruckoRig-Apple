import XCTest
@testable import TruckoRig

/// GB-138 1.10: the add form asks before closing only when something would be lost.
@MainActor
final class AddLoadDirtyTests: XCTestCase {
    func testBlankFormIsNotDirty() {
        XCTAssertFalse(AddLoadViewModel().isDirty)
    }

    func testTypedOrPastedTextMakesTheFormDirty() {
        let typed = AddLoadViewModel()
        typed.draft.tripId = "T-1"
        XCTAssertTrue(typed.isDirty)

        let pasted = AddLoadViewModel()
        pasted.relayText = "Trip ID: T-2"
        XCTAssertTrue(pasted.isDirty)

        let blankPaste = AddLoadViewModel()
        blankPaste.relayText = "   \n"
        XCTAssertFalse(blankPaste.isDirty)
    }
}
