import Foundation
import Security

/// 将 AI API Key 保存到系统钥匙串，不写入状态文件或备份。
enum KeychainStore {
    private static let service = "com.cay.nihonlist"
    private static let account = "ai.apiKey"
    private static let syncDeviceAccount = "sync.deviceID"
    private static let webdavPasswordAccount = "sync.webdavPassword"

    /// 视图刷新频繁调用 hasAIKey；钥匙串查询结果需要缓存，不能每次 body 都执行。
    private static let aiKeyCacheLock = NSLock()
    private static var cachedHasAIKey: Bool?

    private static func invalidateAIKeyCache() {
        aiKeyCacheLock.lock()
        cachedHasAIKey = nil
        aiKeyCacheLock.unlock()
    }

    static func saveAIKey(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        deleteAIKey()
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            // 仅保存在本机、不随加密备份迁移，与设置页「不写入备份」的说明一致。
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
        invalidateAIKeyCache()
    }

    static func readAIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    static func hasAIKey() -> Bool {
        aiKeyCacheLock.lock()
        if let cached = cachedHasAIKey {
            aiKeyCacheLock.unlock()
            return cached
        }
        aiKeyCacheLock.unlock()
        let value: Bool
        if let key = readAIKey() {
            value = !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } else {
            value = false
        }
        aiKeyCacheLock.lock()
        cachedHasAIKey = value
        aiKeyCacheLock.unlock()
        return value
    }

    static func deleteAIKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        invalidateAIKeyCache()
    }

    /// WebDAV 应用密码：只保存在本机钥匙串，不写入 UserDefaults、同步文件或备份。
    static func saveWebDAVPassword(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        deleteWebDAVPassword()
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: webdavPasswordAccount,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func readWebDAVPassword() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: webdavPasswordAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    static func deleteWebDAVPassword() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: webdavPasswordAccount,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// 同步用的本机设备 ID：保存在钥匙串，重装后仍保持一致；不同步给其它设备。
    static func syncDeviceID() -> UUID {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: syncDeviceAccount,
            kSecAttrSynchronizable as String: false,
        ]
        func readExisting() -> UUID? {
            var lookup = query
            lookup[kSecReturnData as String] = true
            lookup[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data,
                  let value = String(data: data, encoding: .utf8),
                  let uuid = UUID(uuidString: value) else { return nil }
            return uuid
        }
        if let existing = readExisting() { return existing }
        let fallbackKey = "sync.deviceFallbackID"
        if let raw = UserDefaults.standard.string(forKey: fallbackKey), let uuid = UUID(uuidString: raw) {
            return uuid
        }
        let identity = UUID()
        var item = query
        item[kSecValueData as String] = Data(identity.uuidString.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem, let existing = readExisting() { return existing }
        if status != errSecSuccess {
            UserDefaults.standard.set(identity.uuidString, forKey: fallbackKey)
        }
        return identity
    }
}
