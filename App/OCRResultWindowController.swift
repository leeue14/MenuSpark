import Cocoa

/// 本地离线文字识别结果预览与导出窗口（继承共用标准窗口基类）
final class OCRResultWindowController: MSWindowController {
    private let sourceURLs: [URL]
    private let didAutoCopy: Bool
    private let onCopy: (String) -> Void
    private let onSaved: (URL) -> Void
    private let onFastTranslate: ((String) -> Void)?
    private let onAIAction: ((AITaskKind, String) -> Void)?
    private let onClosed: () -> Void

    private let badgeIcon = NSImageView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let textView = NSTextView()

    init(
        text: String,
        sourceURLs: [URL],
        didAutoCopy: Bool = false,
        onCopy: @escaping (String) -> Void,
        onSaved: @escaping (URL) -> Void,
        onFastTranslate: ((String) -> Void)? = nil,
        onAIAction: ((AITaskKind, String) -> Void)? = nil,
        onClosed: @escaping () -> Void
    ) {
        self.sourceURLs = sourceURLs
        self.didAutoCopy = didAutoCopy
        self.onCopy = onCopy
        self.onSaved = onSaved
        self.onFastTranslate = onFastTranslate
        self.onAIAction = onAIAction
        self.onClosed = onClosed

        let titleText = sourceURLs.count > 1
            ? L("识别图片文字（\(sourceURLs.count) 张图片）", "Extracted Text (\(sourceURLs.count) images)")
            : L("识别图片文字 — \(sourceURLs.first?.lastPathComponent ?? "")", "Extracted Text — \(sourceURLs.first?.lastPathComponent ?? "")")

        super.init(
            title: titleText,
            contentSize: NSSize(width: 560, height: 390),
            minSize: NSSize(width: 440, height: 280),
            resizable: true,
            autosaveKey: "OCRResultWindow"
        )
        setupUI(initialText: text)
    }

    private func setupUI(initialText: String) {
        let vibrancy = rootEffectView

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = MSStyle.Spacing.md
        root.translatesAutoresizingMaskIntoConstraints = false
        vibrancy.addSubview(root)

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: vibrancy.topAnchor, constant: 14),
            root.leadingAnchor.constraint(equalTo: vibrancy.leadingAnchor, constant: 18),
            root.trailingAnchor.constraint(equalTo: vibrancy.trailingAnchor, constant: -18),
            root.bottomAnchor.constraint(equalTo: vibrancy.bottomAnchor, constant: -16)
        ])

        // 顶部状态栏
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 6

        if let img = NSImage(systemSymbolName: didAutoCopy ? "checkmark.circle.fill" : "text.viewfinder", accessibilityDescription: nil) {
            badgeIcon.image = img
            badgeIcon.contentTintColor = didAutoCopy ? .systemGreen : .secondaryLabelColor
        }
        badgeIcon.setContentHuggingPriority(.required, for: .horizontal)
        headerRow.addArrangedSubview(badgeIcon)

        if didAutoCopy {
            statusLabel.stringValue = L(
                "已自动复制到剪贴板 · 共 \(initialText.count) 字（可直接点击编辑）",
                "Copied to clipboard · \(initialText.count) chars (Click to edit)"
            )
        } else {
            statusLabel.stringValue = L(
                "共 \(initialText.count) 字 · 按回车复制全部，点击文本框可直接编辑",
                "\(initialText.count) chars · Press Return to copy, click to edit"
            )
        }
        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headerRow.addArrangedSubview(statusLabel)

        root.addArrangedSubview(headerRow)
        headerRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // 圆角滚动文本框
        let scrollContainer = NSView()
        scrollContainer.wantsLayer = true
        scrollContainer.layer?.cornerRadius = 10
        scrollContainer.layer?.masksToBounds = true
        scrollContainer.layer?.borderWidth = 0.8
        scrollContainer.layer?.borderColor = NSColor.separatorColor.cgColor
        scrollContainer.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.78)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = NSFont.systemFont(ofSize: 13.5)
        textView.textColor = .labelColor
        textView.string = initialText

        scrollView.documentView = textView
        scrollContainer.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: scrollContainer.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: scrollContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: scrollContainer.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: scrollContainer.bottomAnchor)
        ])

        root.addArrangedSubview(scrollContainer)
        scrollContainer.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        scrollContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true

        // 底部操作栏（全部采用支持首击生效的系统原生按钮）
        let footerRow = NSStackView()
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = MSStyle.Spacing.sm

        let saveTxtBtn = MSNativeButton.make(title: L("存为 .txt", "Save .txt"), target: self, action: #selector(handleSaveTxt))
        footerRow.addArrangedSubview(saveTxtBtn)

        let saveMdBtn = MSNativeButton.make(title: L("存为 .md", "Save .md"), target: self, action: #selector(handleSaveMd))
        footerRow.addArrangedSubview(saveMdBtn)

        if onFastTranslate != nil {
            let fastTransBtn = MSNativeButton.make(title: L("翻译", "Translate"), target: self, action: #selector(handleFastTranslate))
            footerRow.addArrangedSubview(fastTransBtn)
        }

        if ExternalToolManager.loadPreferences().effectiveAIConfig.isReady, onAIAction != nil {
            let aiExplainBtn = MSNativeButton.make(title: L("AI 解释", "AI Explain"), target: self, action: #selector(handleAIExplain))
            footerRow.addArrangedSubview(aiExplainBtn)

            let aiMdBtn = MSNativeButton.make(title: L("转 MD", "Markdown"), target: self, action: #selector(handleAIToMarkdown))
            footerRow.addArrangedSubview(aiMdBtn)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        footerRow.addArrangedSubview(spacer)

        let closeBtn = MSNativeButton.make(title: L("关闭", "Close"), target: self, action: #selector(handleClose), isCancel: true)
        footerRow.addArrangedSubview(closeBtn)

        let copyBtn = MSNativeButton.make(title: L("复制全部", "Copy All"), target: self, action: #selector(handleCopyAll), isDefault: true)
        footerRow.addArrangedSubview(copyBtn)

        root.addArrangedSubview(footerRow)
        footerRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    func showAndFocus() {
        presentAndFocus()
        // 不强制聚焦到多行文本框，打开后直接按回车即可触发默认按钮「复制全部」
        window?.makeFirstResponder(nil)
    }

    override func onWindowWillClose() {
        onClosed()
    }

    @objc private func handleCopyAll() {
        let currentText = textView.string
        onCopy(currentText)
        if let img = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) {
            badgeIcon.image = img
            badgeIcon.contentTintColor = .systemGreen
        }
        statusLabel.stringValue = L("已复制最新全文到剪贴板 · 共 \(currentText.count) 字", "Copied \(currentText.count) chars to clipboard")
    }

    @objc private func handleSaveTxt() { saveText(ext: "txt") }
    @objc private func handleSaveMd() { saveText(ext: "md") }
    @objc private func handleFastTranslate() {
        let currentText = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !currentText.isEmpty else { return }
        onFastTranslate?(currentText)
    }
    @objc private func handleAIExplain() { triggerAI(.explain) }
    @objc private func handleAIToMarkdown() { triggerAI(.toMarkdown) }

    private func triggerAI(_ kind: AITaskKind) {
        let currentText = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !currentText.isEmpty else { return }
        onAIAction?(kind, currentText)
    }

    private func saveText(ext: String) {
        guard let first = sourceURLs.first else { return }
        let dir = first.deletingLastPathComponent()
        let baseName = sourceURLs.count > 1
            ? "OCR识别结果"
            : first.deletingPathExtension().lastPathComponent
        let targetURL = FileCreationHelper.uniqueURL(in: dir, baseName: baseName, ext: ext)
        let data = textView.string.data(using: .utf8) ?? Data()

        do {
            let saved = try FileCreationHelper.createFile(at: targetURL, content: data, executable: false)
            onSaved(saved)
            statusLabel.stringValue = "已保存为 \(saved.lastPathComponent)"
        } catch {
            statusLabel.stringValue = "保存失败：\(error.localizedDescription)"
        }
    }

    @objc private func handleClose() {
        close()
    }
}
