import XCTest
@testable import PlovrenCore

final class AuditAndSearchFeatureTests: XCTestCase {
    func testHashChainVerificationAndTamperDetection() throws {
        let store = HashChainAuditStore(fileURL: nil)
        let t0 = Date(timeIntervalSince1970: 1_766_100_000)

        let r1 = store.append(
            timestamp: t0,
            sourceBundleID: "com.apple.calculator",
            targetBundleID: "com.apple.Notes",
            mode: .v2MinimizeAndLock,
            action: .v2MinimizeAndLock,
            windowAction: .minimizedWindow,
            blockedKeyCount: 5,
            lockDurationMs: 30_000,
            earlyUnlocked: false
        )
        let r2 = store.append(
            timestamp: t0.addingTimeInterval(60),
            sourceBundleID: "com.rogue.Popup",
            targetBundleID: "com.apple.TextEdit",
            mode: .v1DeferredBanner,
            action: .antiDoSQuarantined,
            windowAction: nil,
            blockedKeyCount: 0,
            lockDurationMs: 0,
            earlyUnlocked: false
        )

        XCTAssertEqual(r1.prevHash, HashChainAuditStore.genesisHash)
        XCTAssertEqual(r2.prevHash, r1.entryHash)
        XCTAssertEqual(store.verifyChain(), .valid(count: 2))

        // Tampering with blockedKeyCount in JSON breaks hash-chain verification
        let encoder = JSONEncoder()
        let rawJSON = String(decoding: try encoder.encode(r1), as: UTF8.self)
        let tamperedJSON = rawJSON.replacingOccurrences(of: "\"blockedKeyCount\":5", with: "\"blockedKeyCount\":99")
        let tamperedR1 = try JSONDecoder().decode(AuditRecord.self, from: Data(tamperedJSON.utf8))
        XCTAssertEqual(HashChainAuditStore.verify(records: [tamperedR1, r2]), .tampered(atIndex: 0))
    }

    func testZeroPIISerializedSchemaAndEd25519SignedExport() throws {
        let store = HashChainAuditStore(fileURL: nil)
        store.append(
            timestamp: Date(timeIntervalSince1970: 1_766_100_000),
            sourceBundleID: "com.apple.calculator",
            targetBundleID: "com.apple.Notes",
            mode: .v2MinimizeAndLock,
            action: .v2MinimizeAndLock,
            windowAction: .minimizedWindow,
            blockedKeyCount: 3,
            lockDurationMs: 12_500,
            earlyUnlocked: true
        )

        let signedJSON = try store.exportSignedJSON()
        XCTAssertTrue(signedJSON.verifySignature())
        XCTAssertEqual(signedJSON.recordCount, 1)
        XCTAssertTrue(signedJSON.chainVerified)
        XCTAssertFalse(signedJSON.payload.contains("windowTitle"))
        XCTAssertFalse(signedJSON.payload.contains("keystrokes"))

        let signedCSV = try store.exportSignedCSV()
        XCTAssertTrue(signedCSV.verifySignature())
        XCTAssertTrue(signedCSV.payload.contains("com.apple.calculator"))
    }

    func testTockslipSheafmarkBooleanAndOperatorSearch() throws {
        let r1 = AuditRecord(
            timestampUTC: "2026-12-19T05:00:00Z",
            sourceBundleID: "com.apple.calculator",
            targetBundleID: "com.apple.Notes",
            mode: "v2",
            action: "v2MinimizeAndLock",
            windowAction: "minimizedWindow",
            blockedKeyCount: 7,
            lockDurationMs: 30_000,
            earlyUnlocked: false,
            prevHash: "GENESIS"
        )
        let r2 = AuditRecord(
            timestampUTC: "2026-12-20T09:00:00Z",
            sourceBundleID: "com.apple.Mail",
            targetBundleID: "com.apple.TextEdit",
            mode: "v1",
            action: "v1DeferredBanner",
            windowAction: "none",
            blockedKeyCount: 0,
            lockDurationMs: 0,
            earlyUnlocked: false,
            prevHash: r1.entryHash
        )
        let r3 = AuditRecord(
            timestampUTC: "2026-12-21T12:00:00Z",
            sourceBundleID: "com.rogue.Notifier",
            targetBundleID: "com.apple.Notes",
            mode: "v1",
            action: "antiDoSQuarantined",
            windowAction: "none",
            blockedKeyCount: 0,
            lockDurationMs: 0,
            earlyUnlocked: false,
            prevHash: r2.entryHash
        )
        let all = [r1, r2, r3]

        // Boolean AND + wildcard + numeric blocked:>0
        let m1 = try AuditSearchEngine.filter(records: all, query: "source:com.apple.* AND blocked:>0")
        XCTAssertEqual(m1.map(\.id), [r1.id])

        // Parentheses + OR + NOT
        let m2 = try AuditSearchEngine.filter(records: all, query: "(target:com.apple.Notes OR mode:v1) AND NOT action:v1DeferredBanner")
        XCTAssertEqual(m2.map(\.id), [r1.id, r3.id])

        // Exact phrase + unary exclusion
        let m3 = try AuditSearchEngine.filter(records: all, query: "\"com.apple.Notes\" -source:com.apple.calculator")
        XCTAssertEqual(m3.map(\.id), [r3.id])

        // Date range operators
        let m4 = try AuditSearchEngine.filter(records: all, query: "after:2026-12-20 before:2026-12-20")
        XCTAssertEqual(m4.map(\.id), [r2.id])

        // Empty query returns all
        XCTAssertEqual(try AuditSearchEngine.filter(records: all, query: "   ").count, 3)
    }

    func testSearchParseErrorsAreReportedCleanly() {
        XCTAssertThrowsError(try AuditSearchEngine.filter(records: [], query: "(source:com.apple.Notes")) { error in
            XCTAssertEqual(error as? AuditSearchParseError, .unmatchedOpeningParenthesis)
        }
        XCTAssertThrowsError(try AuditSearchEngine.filter(records: [], query: "\"unclosed phrase")) { error in
            XCTAssertEqual(error as? AuditSearchParseError, .unclosedQuote)
        }
        XCTAssertThrowsError(try AuditSearchEngine.filter(records: [], query: "blocked:>abc")) { error in
            XCTAssertEqual(error as? AuditSearchParseError, .invalidBlockedComparison(">abc"))
        }
    }
}
