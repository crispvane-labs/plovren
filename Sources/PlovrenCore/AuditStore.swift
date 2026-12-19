import CryptoKit
import Foundation

/// Zero-PII forensic audit record for anti-scapegoat proof.
/// Strictly never stores keystroke characters, textbox contents, or window titles.
public struct AuditRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let timestampUTC: String
    public let sourceBundleID: String
    public let targetBundleID: String
    public let mode: String
    public let action: String
    public let windowAction: String
    public let blockedKeyCount: Int
    public let lockDurationMs: Int
    public let earlyUnlocked: Bool
    public let prevHash: String
    public let entryHash: String

    public init(
        id: UUID = UUID(),
        timestampUTC: String,
        sourceBundleID: String,
        targetBundleID: String,
        mode: String,
        action: String,
        windowAction: String,
        blockedKeyCount: Int,
        lockDurationMs: Int,
        earlyUnlocked: Bool,
        prevHash: String
    ) {
        self.id = id
        self.timestampUTC = timestampUTC
        self.sourceBundleID = sourceBundleID
        self.targetBundleID = targetBundleID
        self.mode = mode
        self.action = action
        self.windowAction = windowAction
        self.blockedKeyCount = max(0, blockedKeyCount)
        self.lockDurationMs = max(0, lockDurationMs)
        self.earlyUnlocked = earlyUnlocked
        self.prevHash = prevHash
        self.entryHash = Self.computeHash(
            id: id,
            timestampUTC: timestampUTC,
            sourceBundleID: sourceBundleID,
            targetBundleID: targetBundleID,
            mode: mode,
            action: action,
            windowAction: windowAction,
            blockedKeyCount: max(0, blockedKeyCount),
            lockDurationMs: max(0, lockDurationMs),
            earlyUnlocked: earlyUnlocked,
            prevHash: prevHash
        )
    }

    public static func computeHash(
        id: UUID,
        timestampUTC: String,
        sourceBundleID: String,
        targetBundleID: String,
        mode: String,
        action: String,
        windowAction: String,
        blockedKeyCount: Int,
        lockDurationMs: Int,
        earlyUnlocked: Bool,
        prevHash: String
    ) -> String {
        let canonical = [
            id.uuidString,
            timestampUTC,
            sourceBundleID,
            targetBundleID,
            mode,
            action,
            windowAction,
            String(blockedKeyCount),
            String(lockDurationMs),
            earlyUnlocked ? "true" : "false",
            prevHash
        ].joined(separator: "|")

        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func recomputedHash() -> String {
        Self.computeHash(
            id: id,
            timestampUTC: timestampUTC,
            sourceBundleID: sourceBundleID,
            targetBundleID: targetBundleID,
            mode: mode,
            action: action,
            windowAction: windowAction,
            blockedKeyCount: blockedKeyCount,
            lockDurationMs: lockDurationMs,
            earlyUnlocked: earlyUnlocked,
            prevHash: prevHash
        )
    }
}

/// Result of verifying the SHA-256 hash chain across all stored audit records.
public enum AuditChainVerification: Equatable, Sendable {
    case valid(count: Int)
    case tampered(atIndex: Int)

    public var isValid: Bool {
        if case .valid = self { return true }
        return false
    }

    public var summaryText: String {
        switch self {
        case let .valid(count):
            return "Chain Verified (\(count) \(count == 1 ? "entry" : "entries"))"
        case let .tampered(index):
            return "Tamper Detected at Entry #\(index + 1)"
        }
    }
}

/// Ed25519-signed forensic export envelope (JSON or CSV payload + detached signature + public key).
public struct SignedAuditExport: Codable, Equatable, Sendable {
    public let format: String
    public let exportedAtUTC: String
    public let recordCount: Int
    public let chainVerified: Bool
    public let publicKeyBase64: String
    public let signatureBase64: String
    public let payload: String

    public func verifySignature() -> Bool {
        guard let pubData = Data(base64Encoded: publicKeyBase64),
              let sigData = Data(base64Encoded: signatureBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: pubData) else {
            return false
        }
        return publicKey.isValidSignature(sigData, for: Data(payload.utf8))
    }
}

/// Local-only, append-only SHA-256 hash-chained forensic audit store with Ed25519 signed export.
public final class HashChainAuditStore: @unchecked Sendable {
    public static let genesisHash = "GENESIS"

    private let fileURL: URL?
    private let signingKey: Curve25519.Signing.PrivateKey
    private let lock = NSLock()
    private var records: [AuditRecord] = []

    /// Pass `fileURL: nil` for an in-memory store (ideal for unit tests).
    public init(fileURL: URL? = nil, signingKey: Curve25519.Signing.PrivateKey = Curve25519.Signing.PrivateKey()) {
        self.fileURL = fileURL
        self.signingKey = signingKey
        if let fileURL {
            self.records = Self.loadRecords(from: fileURL)
        }
    }

    public static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Plovren", isDirectory: true)
            .appendingPathComponent("audit-log.jsonl")
    }

    public func allRecords() -> [AuditRecord] {
        lock.withLock { records }
    }

    @discardableResult
    public func append(
        timestamp: Date = Date(),
        sourceBundleID: String,
        targetBundleID: String,
        mode: ProtectionMode,
        action: ResolvedProtectionAction,
        windowAction: WindowMinimizeAction?,
        blockedKeyCount: Int,
        lockDurationMs: Int,
        earlyUnlocked: Bool
    ) -> AuditRecord {
        lock.withLock {
            let prevHash = records.last?.entryHash ?? Self.genesisHash
            let iso = Self.iso8601UTCString(from: timestamp)
            let record = AuditRecord(
                timestampUTC: iso,
                sourceBundleID: sourceBundleID,
                targetBundleID: targetBundleID,
                mode: mode == .v2MinimizeAndLock ? "v2" : "v1",
                action: action.rawValue,
                windowAction: windowAction?.rawValue ?? "none",
                blockedKeyCount: blockedKeyCount,
                lockDurationMs: lockDurationMs,
                earlyUnlocked: earlyUnlocked,
                prevHash: prevHash
            )
            records.append(record)
            persistAppend(record)
            return record
        }
    }

    public func verifyChain() -> AuditChainVerification {
        lock.withLock {
            Self.verify(records: records)
        }
    }

    public static func verify(records: [AuditRecord]) -> AuditChainVerification {
        var expectedPrev = genesisHash
        for (index, record) in records.enumerated() {
            if record.prevHash != expectedPrev {
                return .tampered(atIndex: index)
            }
            if record.entryHash != record.recomputedHash() {
                return .tampered(atIndex: index)
            }
            expectedPrev = record.entryHash
        }
        return .valid(count: records.count)
    }

    public func exportSignedJSON(records subset: [AuditRecord]? = nil) throws -> SignedAuditExport {
        let targetRecords = subset ?? allRecords()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payloadData = try encoder.encode(targetRecords)
        let payloadString = String(decoding: payloadData, as: UTF8.self)
        return try signExport(format: "json", payload: payloadString, recordCount: targetRecords.count)
    }

    public func exportSignedCSV(records subset: [AuditRecord]? = nil) throws -> SignedAuditExport {
        let targetRecords = subset ?? allRecords()
        var lines: [String] = [
            "id,timestampUTC,sourceBundleID,targetBundleID,mode,action,windowAction,blockedKeyCount,lockDurationMs,earlyUnlocked,prevHash,entryHash"
        ]
        for r in targetRecords {
            let row = [
                r.id.uuidString,
                r.timestampUTC,
                Self.escapeCSV(r.sourceBundleID),
                Self.escapeCSV(r.targetBundleID),
                r.mode,
                r.action,
                r.windowAction,
                String(r.blockedKeyCount),
                String(r.lockDurationMs),
                r.earlyUnlocked ? "true" : "false",
                r.prevHash,
                r.entryHash
            ].joined(separator: ",")
            lines.append(row)
        }
        let payloadString = lines.joined(separator: "\n")
        return try signExport(format: "csv", payload: payloadString, recordCount: targetRecords.count)
    }

    private func signExport(format: String, payload: String, recordCount: Int) throws -> SignedAuditExport {
        let signature = try signingKey.signature(for: Data(payload.utf8))
        let verification = verifyChain()
        return SignedAuditExport(
            format: format,
            exportedAtUTC: Self.iso8601UTCString(from: Date()),
            recordCount: recordCount,
            chainVerified: verification.isValid,
            publicKeyBase64: signingKey.publicKey.rawRepresentation.base64EncodedString(),
            signatureBase64: signature.base64EncodedString(),
            payload: payload
        )
    }

    private func persistAppend(_ record: AuditRecord) {
        guard let fileURL else { return }
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(record),
              let line = String(data: data, encoding: .utf8) else {
            return
        }
        let lineData = Data((line + "\n").utf8)
        if FileManager.default.fileExists(atPath: fileURL.path),
           let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: lineData)
        } else {
            try? lineData.write(to: fileURL, options: .atomic)
        }
    }

    private static func loadRecords(from fileURL: URL) -> [AuditRecord] {
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return []
        }
        let decoder = JSONDecoder()
        return content
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> AuditRecord? in
                guard let data = line.data(using: .utf8) else { return nil }
                return try? decoder.decode(AuditRecord.self, from: data)
            }
    }

    private static func iso8601UTCString(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}
