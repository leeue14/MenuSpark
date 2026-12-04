import Foundation

/// BYOK API Key 安全私有存储：
/// 存放在仅当前用户可读写的 0700/0600 独立私有目录（SparkDotPrivate），
/// 1. 绝不写入共享的 preferences.json，沙盒 FinderSync 扩展完全不可触达；
/// 2. 相比绑定 CDHash 的 ad-hoc Keychain，本地重新编译升级后不会反复弹出系统钥匙串密码框。
enum AISecretStore {
    private static var privateDirURL: URL {
        AppConfig.privateDirectoryURL
    }

    private static var keyFileURL: URL {
        privateDirURL.appendingPathComponent("ai_api_key.secret")
    }

    static func loadAPIKey() -> String? {
        guard let data = try? Data(contentsOf: keyFileURL),
              let raw = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @discardableResult
    static func saveAPIKey(_ apiKey: String) -> Bool {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteAPIKey()
            return true
        }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: privateDirURL, withIntermediateDirectories: true)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: privateDirURL.path)
            let data = Data(trimmed.utf8)
            try data.write(to: keyFileURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyFileURL.path)
            return true
        } catch {
            return false
        }
    }

    static func deleteAPIKey() {
        try? FileManager.default.removeItem(at: keyFileURL)
    }

    static func hasSavedKey() -> Bool {
        loadAPIKey() != nil
    }
}
