import Foundation

struct PackedContextResult {
    let markdown: String
    let fileCount: Int
    let skippedCount: Int
    let sensitiveSkippedCount: Int
    let estimatedTokens: Int
    let truncated: Bool
}

struct TreeResult {
    let treeText: String
    let entryCount: Int
    let truncated: Bool
}

enum AIContextPacker {
    static let maxFileSizeBytes = 256 * 1024        // 单文件最大 256 KB
    static let maxTotalBytes = 1_500 * 1024         // 总文本最大 1.5 MB
    static let maxFileCount = 100                   // 最多打包 100 个文件

    static let ignoredDirectoryNames: Set<String> = [
        ".git", ".svn", ".hg", "node_modules", ".next", ".nuxt",
        "dist", "build", "target", ".venv", "venv", "__pycache__",
        ".idea", ".vscode", ".DS_Store", "Pods", ".gradle",
        "DerivedData", "vendor", ".cache", ".turbo", "coverage",
        ".build", ".swiftpm"
    ]

    static let ignoredFileNames: Set<String> = [
        ".DS_Store", "package-lock.json", "yarn.lock", "pnpm-lock.yaml",
        "Cargo.lock", "Podfile.lock", "go.sum"
    ]

    /// 默认屏蔽的敏感密钥与凭据文件，防止误贴给外部 AI
    static let sensitiveExactNames: Set<String> = [
        ".env", "id_rsa", "id_ed25519", "id_ecdsa", "id_dsa",
        ".npmrc", ".pypirc", ".netrc", "credentials.json"
    ]

    static let sensitiveExtensions: Set<String> = [
        "pem", "key", "p12", "pfx", "jks", "keystore", "mobileprovision", "cer", "der"
    ]

    static let binaryExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "bmp", "ico", "icns", "tiff", "heic", "psd",
        "pdf", "zip", "tar", "gz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "iso",
        "mp4", "mov", "avi", "mkv", "webm", "mp3", "wav", "flac", "aac", "m4a",
        "woff", "woff2", "ttf", "otf", "eot",
        "exe", "dll", "dylib", "so", "a", "o", "class", "jar", "pyc", "pyo", "wasm",
        "sqlite", "sqlite3", "db", "realm", "bin", "dat", "doc", "docx", "xls", "xlsx", "ppt", "pptx"
    ]

    static func isSensitiveFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if sensitiveExactNames.contains(name) { return true }
        if name.hasPrefix(".env.") && !name.hasSuffix(".example") && !name.hasSuffix(".sample") && !name.hasSuffix(".template") {
            return true
        }
        if name.hasPrefix("secrets.") || name.hasSuffix(".secret") || name.hasSuffix(".secrets") {
            return true
        }
        if sensitiveExtensions.contains(url.pathExtension.lowercased()) {
            return true
        }
        return false
    }

    /// 将选中的文件或目录打包为适合喂给 AI 的 Markdown 上下文
    static func pack(urls: [URL]) -> PackedContextResult {
        let fm = FileManager.default
        let baseRoot = commonBaseDirectory(for: urls)
        var collectedFiles: [URL] = []
        var skipped = 0
        var sensitiveSkipped = 0
        var truncated = false

        func visit(_ url: URL) {
            if collectedFiles.count >= maxFileCount {
                truncated = true
                return
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return }

            let name = url.lastPathComponent
            if isDir.boolValue {
                if ignoredDirectoryNames.contains(name) {
                    return
                }
                guard let children = try? fm.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                    options: []
                ) else { return }

                let sorted = children.sorted {
                    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
                }
                for child in sorted {
                    if collectedFiles.count >= maxFileCount {
                        truncated = true
                        break
                    }
                    if (try? child.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                        continue
                    }
                    visit(child)
                }
            } else {
                if isSensitiveFile(url) {
                    sensitiveSkipped += 1
                    skipped += 1
                    return
                }
                if ignoredFileNames.contains(name) {
                    skipped += 1
                    return
                }
                if binaryExtensions.contains(url.pathExtension.lowercased()) {
                    skipped += 1
                    return
                }
                collectedFiles.append(url)
            }
        }

        for url in urls {
            visit(url)
        }

        var sections: [String] = []
        var includedCount = 0
        var totalBytes = 0

        for fileURL in collectedFiles {
            guard let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
                  let fileSize = (attrs[.size] as? NSNumber)?.intValue else {
                skipped += 1
                continue
            }
            if fileSize > maxFileSizeBytes {
                skipped += 1
                continue
            }
            if totalBytes + fileSize > maxTotalBytes {
                truncated = true
                skipped += 1
                continue
            }
            guard let data = try? Data(contentsOf: fileURL) else {
                skipped += 1
                continue
            }
            if isLikelyBinary(data) {
                skipped += 1
                continue
            }
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                skipped += 1
                continue
            }

            let relPath = relativePath(of: fileURL, from: baseRoot)
            let lang = markdownLanguage(for: fileURL)
            let fence = text.contains("```") ? "````" : "```"
            let trimmedBody = text.hasSuffix("\n") ? text : (text + "\n")
            sections.append("## `\(relPath)`\n\n\(fence)\(lang)\n\(trimmedBody)\(fence)")
            includedCount += 1
            totalBytes += data.count
        }

        var header = "# Context (\(includedCount) files)"
        var notes: [String] = []
        if sensitiveSkipped > 0 { notes.append("protected \(sensitiveSkipped) secret file(s)") }
        let otherSkipped = skipped - sensitiveSkipped
        if otherSkipped > 0 { notes.append("skipped \(otherSkipped) binary/large/ignored") }
        if truncated { notes.append("limit reached") }
        if !notes.isEmpty {
            header += " — " + notes.joined(separator: ", ")
        }

        let body = ([header] + sections).joined(separator: "\n\n")
        let tokens = estimateTokens(body)

        return PackedContextResult(
            markdown: body,
            fileCount: includedCount,
            skippedCount: skipped,
            sensitiveSkippedCount: sensitiveSkipped,
            estimatedTokens: tokens,
            truncated: truncated
        )
    }

    /// 生成干净的目录树文本
    static func buildTree(for directory: URL, maxDepth: Int = 4, maxEntries: Int = 300) -> TreeResult {
        let fm = FileManager.default
        var lines: [String] = ["\(directory.lastPathComponent)/"]
        var count = 0
        var truncated = false

        func walk(_ dir: URL, prefix: String, depth: Int) {
            guard depth < maxDepth else { return }
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            ) else { return }

            let filtered = items.filter { url in
                let name = url.lastPathComponent
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                if isDir {
                    return !ignoredDirectoryNames.contains(name)
                }
                return name != ".DS_Store"
            }.sorted { a, b in
                let aDir = (try? a.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                let bDir = (try? b.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                if aDir != bDir { return aDir }
                return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
            }

            for (idx, item) in filtered.enumerated() {
                if count >= maxEntries {
                    truncated = true
                    lines.append("\(prefix)└── … (已达到 \(maxEntries) 项上限)")
                    return
                }
                let isLast = (idx == filtered.count - 1)
                let connector = isLast ? "└── " : "├── "
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                let isSymlink = (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
                let suffix = isDir ? "/" : ""
                lines.append("\(prefix)\(connector)\(item.lastPathComponent)\(suffix)")
                count += 1

                if isDir && !isSymlink {
                    let childPrefix = prefix + (isLast ? "    " : "│   ")
                    walk(item, prefix: childPrefix, depth: depth + 1)
                    if truncated { return }
                }
            }
        }

        walk(directory, prefix: "", depth: 0)
        return TreeResult(treeText: lines.joined(separator: "\n"), entryCount: count, truncated: truncated)
    }

    /// 估算 Token 数（兼容中英文）
    static func estimateTokens(_ text: String) -> Int {
        var cjkCount = 0
        var otherCount = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x3000...0x303F).contains(v) {
                cjkCount += 1
            } else {
                otherCount += 1
            }
        }
        let est = Double(cjkCount) * 0.7 + Double(otherCount) / 4.0
        return max(1, Int(est.rounded()))
    }

    static func formatTokens(_ count: Int) -> String {
        if count >= 1000 {
            return String(format: "~%.1fk tokens", Double(count) / 1000.0)
        }
        return "~\(count) tokens"
    }

    /// 生成 @引用路径（贴入 Claude Code / Codex / Cursor）
    static func formatAtReferences(for urls: [URL]) -> String {
        urls.map { url in
            let p = url.path
            if p.contains(" ") {
                return "@\"\(p)\""
            }
            return "@\(p)"
        }.joined(separator: "\n")
    }

    // MARK: - Helpers

    private static func isLikelyBinary(_ data: Data) -> Bool {
        let sampleLen = min(data.count, 8192)
        if sampleLen == 0 { return false }
        return data.prefix(sampleLen).contains(0)
    }

    private static func commonBaseDirectory(for urls: [URL]) -> URL {
        guard let first = urls.first else { return URL(fileURLWithPath: "/") }
        let fm = FileManager.default
        if urls.count == 1 {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: first.path, isDirectory: &isDir), isDir.boolValue {
                return first
            }
            return first.deletingLastPathComponent()
        }
        var common = first.deletingLastPathComponent().pathComponents
        for url in urls.dropFirst() {
            let comps = url.deletingLastPathComponent().pathComponents
            var i = 0
            while i < common.count && i < comps.count && common[i] == comps[i] {
                i += 1
            }
            common = Array(common.prefix(i))
        }
        if common.isEmpty { return URL(fileURLWithPath: "/") }
        return NSURL.fileURL(withPathComponents: common) ?? first.deletingLastPathComponent()
    }

    private static func relativePath(of fileURL: URL, from base: URL) -> String {
        let basePath = base.path.hasSuffix("/") ? base.path : (base.path + "/")
        if fileURL.path.hasPrefix(basePath) {
            return String(fileURL.path.dropFirst(basePath.count))
        }
        return fileURL.lastPathComponent
    }

    private static func markdownLanguage(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "swift": return "swift"
        case "go": return "go"
        case "ts": return "ts"
        case "tsx": return "tsx"
        case "js", "mjs", "cjs": return "js"
        case "jsx": return "jsx"
        case "py": return "python"
        case "rb": return "ruby"
        case "rs": return "rust"
        case "java": return "java"
        case "kt", "kts": return "kotlin"
        case "c", "h": return "c"
        case "cpp", "cc", "cxx", "hpp": return "cpp"
        case "m", "mm": return "objc"
        case "sh", "bash", "zsh": return "bash"
        case "json": return "json"
        case "yml", "yaml": return "yaml"
        case "toml": return "toml"
        case "xml", "plist", "html": return "xml"
        case "css", "scss": return "css"
        case "sql": return "sql"
        case "md", "markdown": return "markdown"
        case "dockerfile": return "dockerfile"
        default:
            if url.lastPathComponent.lowercased() == "dockerfile" { return "dockerfile" }
            if url.lastPathComponent.lowercased() == "makefile" { return "makefile" }
            return ""
        }
    }
}
