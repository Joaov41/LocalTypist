import CryptoKit
import Foundation
import LocalTypistCore
import Security

@MainActor
final class TypingHistoryStore: ObservableObject {
    @Published private(set) var recordCount = 0

    private let fileURL: URL
    private let legacyKeyURL: URL
    private let keychainService = "LocalTypist.TypingHistory"
    private let keychainAccount = "history-encryption-key"
    private let maxRecords = 500
    private let maxRecordCharacters = 1_500
    private let redactor = SensitiveTextRedactor()
    private var records: [TypingHistoryRecord] = []

    init(fileManager: FileManager = .default) {
        let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("LocalTypist", isDirectory: true)
        try? fileManager.createDirectory(at: baseURL, withIntermediateDirectories: true)
        fileURL = baseURL.appendingPathComponent("typingHistory.enc")
        legacyKeyURL = baseURL.appendingPathComponent("typingHistory.key")
        load()
    }

    func record(text: String, bundleID: String, appName: String, acceptedCompletion: Bool) {
        let trimmed = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n\n\n", with: "\n\n")
        let sanitized = redactor.redacted(trimmed)
        guard sanitized.count >= 12 else { return }

        let clipped = String(sanitized.suffix(maxRecordCharacters))
        records.append(
            TypingHistoryRecord(
                createdAt: Date(),
                bundleID: bundleID,
                appName: appName,
                text: clipped,
                acceptedCompletion: acceptedCompletion
            )
        )

        if records.count > maxRecords {
            records.removeFirst(records.count - maxRecords)
        }
        recordCount = records.count
        save()
    }

    func context(maxCharacters: Int, strength: Double) -> String {
        guard strength > 0, !records.isEmpty else { return "" }
        let clampedStrength = min(max(strength, 0), 1)
        let targetCount = max(1, Int((Double(records.count) * clampedStrength).rounded(.up)))
        let recent = records.suffix(targetCount)
        let joined = recent
            .map { "- [\($0.appName)] \($0.text)" }
            .joined(separator: "\n")
        return String(joined.suffix(maxCharacters))
    }

    func deleteAll() {
        records = []
        recordCount = 0
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func load() {
        guard let encrypted = try? Data(contentsOf: fileURL),
              let decrypted = decrypt(encrypted),
              let decoded = try? JSONDecoder.iso8601.decode([TypingHistoryRecord].self, from: decrypted) else {
            records = []
            recordCount = 0
            return
        }
        records = decoded
        recordCount = decoded.count
    }

    private func save() {
        guard let data = try? JSONEncoder.iso8601.encode(records),
              let encrypted = encrypt(data) else {
            return
        }
        try? encrypted.write(to: fileURL, options: .atomic)
    }

    private func encrypt(_ data: Data) -> Data? {
        guard let key = localHistoryKey() else { return nil }
        return try? AES.GCM.seal(data, using: key).combined
    }

    private func decrypt(_ data: Data) -> Data? {
        guard let key = localHistoryKey(),
              let sealedBox = try? AES.GCM.SealedBox(combined: data) else {
            return nil
        }
        return try? AES.GCM.open(sealedBox, using: key)
    }

    private func localHistoryKey() -> SymmetricKey? {
        if let data = keychainKeyData(), data.count == 32 {
            return SymmetricKey(data: data)
        }

        if let data = try? Data(contentsOf: legacyKeyURL), data.count == 32 {
            _ = saveKeychainKeyData(data)
            try? FileManager.default.removeItem(at: legacyKeyURL)
            return SymmetricKey(data: data)
        }

        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        guard saveKeychainKeyData(data) else { return nil }
        return key
    }

    private func keychainQuery(returnData: Bool = false) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]

        if returnData {
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
        }

        return query
    }

    private func keychainKeyData() -> Data? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(keychainQuery(returnData: true) as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    private func saveKeychainKeyData(_ data: Data) -> Bool {
        var attributes = keychainQuery()
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecSuccess {
            return true
        }

        guard status == errSecDuplicateItem else {
            return false
        }

        let updateStatus = SecItemUpdate(
            keychainQuery() as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        return updateStatus == errSecSuccess
    }
}

private struct TypingHistoryRecord: Codable {
    var createdAt: Date
    var bundleID: String
    var appName: String
    var text: String
    var acceptedCompletion: Bool
}

private extension JSONEncoder {
    static var iso8601: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
