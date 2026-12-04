import Cocoa

enum ClipboardSaveError: LocalizedError {
    case emptyClipboard

    var errorDescription: String? {
        switch self {
        case .emptyClipboard:
            return "剪贴板中没有可保存的图片或文本内容"
        }
    }
}

/// 将剪贴板内容智能存为文件（自动识别图片 -> .png、JSON -> .json、Markdown -> .md、文本 -> .txt）
enum ClipboardFileSaver {
    static func saveClipboard(to directory: URL) throws -> URL {
        let pb = NSPasteboard.general

        // 1. 优先检测图片（截图/复制的图片）
        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let pngData = rep.representation(using: .png, properties: [:]) {
            let target = FileCreationHelper.uniqueURL(in: directory, baseName: "剪贴板图片", ext: "png")
            return try FileCreationHelper.createFile(at: target, content: pngData, executable: false)
        }

        // 2. 文本内容智能识别后缀
        if let text = pb.string(forType: .string), !text.isEmpty {
            let (baseName, ext) = inferFileType(for: text)
            let data = text.data(using: .utf8) ?? Data()
            let target = FileCreationHelper.uniqueURL(in: directory, baseName: baseName, ext: ext)
            return try FileCreationHelper.createFile(at: target, content: data, executable: false)
        }

        throw ClipboardSaveError.emptyClipboard
    }

    static func inferFileType(for text: String) -> (baseName: String, ext: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // JSON 检测
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            if let data = trimmed.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data)) != nil {
                return ("剪贴板数据", "json")
            }
        }

        // Markdown 检测
        if trimmed.hasPrefix("# ") || trimmed.contains("\n## ") || trimmed.contains("\n```") {
            return ("剪贴板笔记", "md")
        }

        return ("剪贴板文本", "txt")
    }
}
