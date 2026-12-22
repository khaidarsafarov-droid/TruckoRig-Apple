import XCTest
@testable import TruckoRig

final class PayloadSealerTests: XCTestCase {
    #if DEBUG
    override func tearDown() {
        ShareInboxCrypto.engine.testingKey = nil
        ShareInboxCrypto.engine.keyStore = SystemSealerKeyStore()
        super.tearDown()
    }
    #endif

    func testOpenDoesNotCreateAKey() throws {
        #if DEBUG
        let memory = MemorySealerKeyStore()
        ShareInboxCrypto.engine.testingKey = nil
        ShareInboxCrypto.engine.keyStore = memory
        let sealed = ShareInboxCrypto.magic + Data(repeating: 0xAB, count: 48)
        XCTAssertThrowsError(try ShareInboxCrypto.engine.open(sealed)) { error in
            XCTAssertEqual(error as? PayloadSealer.Failure, .keyUnavailable)
        }
        XCTAssertEqual(memory.addCount, 0)
        #else
        throw XCTSkip("The in-memory key store is compiled into Debug builds.")
        #endif
    }

    func testDuplicateAddRereadsTheStoredKey() throws {
        #if DEBUG
        let memory = MemorySealerKeyStore()
        let winner = Data(repeating: 0x11, count: 32)
        memory.forceDuplicate = true
        memory.winner = winner
        ShareInboxCrypto.engine.testingKey = nil
        ShareInboxCrypto.engine.keyStore = memory
        let plain = Data("hello".utf8)
        let sealed = try ShareInboxCrypto.engine.seal(plain)
        XCTAssertEqual(memory.addCount, 1)
        XCTAssertEqual(memory.item, winner)
        ShareInboxCrypto.engine.testingKey = winner
        XCTAssertEqual(try ShareInboxCrypto.engine.open(sealed), plain)
        #else
        throw XCTSkip("The in-memory key store is compiled into Debug builds.")
        #endif
    }
}
