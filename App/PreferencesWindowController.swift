import Cocoa

protocol PreferencesWindowDelegate: AnyObject {
    func preferencesIsFinderExtensionEnabled() -> Bool
    func preferencesIsLaunchAtLoginEnabled() -> Bool
    func preferencesToggleLaunchAtLogin()
    func preferencesOpenExtensionsSettings()
    func preferencesOpenTemplatesFolder()
    func preferencesAddCustomApp()
    func preferencesRemoveCustomApp(id: String)
    func preferencesRefreshTools(completion: @escaping ([ExternalTool]) -> Void)
    func preferencesCheckUpdates()
    func preferencesDidChangeSettings()
}

/// 现代原生毛玻璃「偏好设置」窗口（通用 / 右键菜单 / 终端与应用 / 窗口整理 / AI 引擎）
final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    weak var prefsDelegate: PreferencesWindowDelegate?

    private let appTitleLabel = NSTextField(labelWithString: "")
    private let appSubLabel = NSTextField(labelWithString: "")
    private let segmented = NSSegmentedControl(labels: ["", "", "", "", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let pageContainer = NSView()
    private let footerAuthorLabel = NSTextField(labelWithString: "")
    private let footerGithubButton = NSButton(title: "", target: nil, action: nil)
    private let footerCoffeeButton = NSButton(title: "", target: nil, action: nil)

    // Tab 1: 通用
    private let extStatusBadge = NSTextField(labelWithString: "")
    private let axStatusBadge = NSTextField(labelWithString: "")
    private let languagePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let launchAtLoginCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let autoUpdateCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let autoCopyOCRCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let captureShortcutPopup = NSPopUpButton(frame: .zero, pullsDown: false)

    // Tab 2: 右键菜单开关
    private var menuCheckboxes: [String: NSButton] = [:]

    // Tab 3: 终端与应用
    private let terminalsStack = NSStackView()
    private let customAppsStack = NSStackView()

    // Tab 4: 窗口整理
    private let hotkeysCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let gapSlider = NSSlider(value: 8, minValue: 0, maxValue: 16, target: nil, action: nil)
    private let gapValueLabel = NSTextField(labelWithString: "8 px")

    // Tab 5: AI 引擎 (BYOK API + 本机官方 CLI)
    private let aiEnabledCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let aiModeSegmented = NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let aiPresetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let aiBaseURLField = NSTextField(string: "")
    private let aiModelCombo = NSComboBox(frame: .zero)
    private let aiAPIKeySecureField = NSSecureTextField(string: "")
    private let aiAPIKeyPlainField = NSTextField(string: "")
    private var aiKeyRevealed = false
    private let aiVisionCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let aiCLIPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let aiCLIPathLabel = NSTextField(labelWithString: "")
    private let aiTestStatusLabel = NSTextField(labelWithString: "")
    private var aiTestButton: NSButton?
    private var aiSelectedMode: AIEngineMode = .api

    init(delegate: PreferencesWindowDelegate) {
        self.prefsDelegate = delegate

        // 使用标准 NSWindow + hidesOnDeactivate = false，切去浏览器复制 Key 时绝不自动隐藏
        // 锁定紧凑 640×624 尺寸，所有长文本强制换行或截断，彻底杜绝超宽变形
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 624),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.minSize = NSSize(width: 640, height: 624)
        win.maxSize = NSSize(width: 640, height: 624)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.hidesOnDeactivate = false
        win.backgroundColor = .clear
        win.isOpaque = false

        super.init(window: win)
        win.delegate = self
        setupUI()
        reloadData()
        win.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        guard let window = window else { return }

        let vibrancy = NSVisualEffectView(frame: window.contentRect(forFrameRect: window.frame))
        vibrancy.material = .windowBackground
        vibrancy.blendingMode = .behindWindow
        vibrancy.state = .active
        window.contentView = vibrancy

        // 顶部头部（App 图标 + 名称 + 分页导航）
        let header = NSStackView()
        header.orientation = .vertical
        header.alignment = .centerX
        header.spacing = 12
        header.translatesAutoresizingMaskIntoConstraints = false
        vibrancy.addSubview(header)

        let brandRow = NSStackView()
        brandRow.orientation = .horizontal
        brandRow.alignment = .centerY
        brandRow.spacing = 10

        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 36).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 36).isActive = true
        brandRow.addArrangedSubview(iconView)

        let titleCol = NSStackView()
        titleCol.orientation = .vertical
        titleCol.alignment = .leading
        titleCol.spacing = 1

        appTitleLabel.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        titleCol.addArrangedSubview(appTitleLabel)

        appSubLabel.font = NSFont.systemFont(ofSize: 11.5)
        appSubLabel.textColor = .secondaryLabelColor
        appSubLabel.lineBreakMode = .byTruncatingTail
        appSubLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleCol.addArrangedSubview(appSubLabel)
        brandRow.addArrangedSubview(titleCol)

        header.addArrangedSubview(brandRow)

        segmented.segmentStyle = .texturedRounded
        segmented.selectedSegment = 0
        segmented.target = self
        segmented.action = #selector(tabChanged)
        header.addArrangedSubview(segmented)

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        vibrancy.addSubview(sep)

        pageContainer.translatesAutoresizingMaskIntoConstraints = false
        vibrancy.addSubview(pageContainer)

        // 底部极简署名与赞赏页脚（不打扰、可点击）
        let footerSep = NSBox()
        footerSep.boxType = .separator
        footerSep.translatesAutoresizingMaskIntoConstraints = false
        vibrancy.addSubview(footerSep)

        footerAuthorLabel.font = NSFont.systemFont(ofSize: 11.5)
        footerAuthorLabel.textColor = .secondaryLabelColor
        footerAuthorLabel.lineBreakMode = .byTruncatingTail
        footerAuthorLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        footerAuthorLabel.translatesAutoresizingMaskIntoConstraints = false

        footerGithubButton.bezelStyle = .rounded
        footerGithubButton.controlSize = .small
        footerGithubButton.target = self
        footerGithubButton.action = #selector(openGitHubRepo)
        footerGithubButton.translatesAutoresizingMaskIntoConstraints = false

        footerCoffeeButton.bezelStyle = .rounded
        footerCoffeeButton.controlSize = .small
        footerCoffeeButton.target = self
        footerCoffeeButton.action = #selector(openSponsorWindow)
        footerCoffeeButton.translatesAutoresizingMaskIntoConstraints = false

        vibrancy.addSubview(footerAuthorLabel)
        vibrancy.addSubview(footerGithubButton)
        vibrancy.addSubview(footerCoffeeButton)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: vibrancy.topAnchor, constant: 24),
            header.leadingAnchor.constraint(equalTo: vibrancy.leadingAnchor, constant: 24),
            header.trailingAnchor.constraint(equalTo: vibrancy.trailingAnchor, constant: -24),

            sep.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            sep.leadingAnchor.constraint(equalTo: vibrancy.leadingAnchor, constant: 20),
            sep.trailingAnchor.constraint(equalTo: vibrancy.trailingAnchor, constant: -20),

            pageContainer.topAnchor.constraint(equalTo: sep.bottomAnchor, constant: 14),
            pageContainer.leadingAnchor.constraint(equalTo: vibrancy.leadingAnchor, constant: 24),
            pageContainer.trailingAnchor.constraint(equalTo: vibrancy.trailingAnchor, constant: -24),
            pageContainer.bottomAnchor.constraint(equalTo: footerSep.topAnchor, constant: -10),

            footerSep.leadingAnchor.constraint(equalTo: vibrancy.leadingAnchor, constant: 20),
            footerSep.trailingAnchor.constraint(equalTo: vibrancy.trailingAnchor, constant: -20),
            footerSep.bottomAnchor.constraint(equalTo: footerCoffeeButton.topAnchor, constant: -8),

            footerAuthorLabel.leadingAnchor.constraint(equalTo: vibrancy.leadingAnchor, constant: 24),
            footerAuthorLabel.centerYAnchor.constraint(equalTo: footerCoffeeButton.centerYAnchor),
            footerAuthorLabel.trailingAnchor.constraint(lessThanOrEqualTo: footerGithubButton.leadingAnchor, constant: -10),

            footerCoffeeButton.trailingAnchor.constraint(equalTo: vibrancy.trailingAnchor, constant: -24),
            footerCoffeeButton.bottomAnchor.constraint(equalTo: vibrancy.bottomAnchor, constant: -10),

            footerGithubButton.trailingAnchor.constraint(equalTo: footerCoffeeButton.leadingAnchor, constant: -8),
            footerGithubButton.centerYAnchor.constraint(equalTo: footerCoffeeButton.centerYAnchor)
        ])

        refreshChromeStrings()
        renderCurrentTab()
    }

    private func refreshChromeStrings() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
        appTitleLabel.stringValue = "\(L10n.brandFullName)  v\(version)"
        appSubLabel.stringValue = L(
            "AI 时代的 macOS 访达右键与桌面效率伴侣 · 本地优先 · 可选自带 Key",
            "Native macOS Finder & Desktop Companion · Local-First · Optional BYOK AI"
        )
        footerAuthorLabel.stringValue = L(
            "由 \(AppConfig.authorNameZh) 打造（源码公开） · 抖音：\(AppConfig.douyinName)",
            "Crafted by \(AppConfig.authorNameEn) (@leeue14) · Douyin: \(AppConfig.douyinName)"
        )
        footerGithubButton.title = L("GitHub 主页", "GitHub")
        footerCoffeeButton.title = L("请喝咖啡 ☕", "Buy Me a Coffee ☕")
        let labels = [
            L("通用", "General"),
            L("右键菜单", "Context Menu"),
            L("终端与应用", "Tools & Apps"),
            L("窗口整理", "Windows"),
            L("AI 引擎", "AI Engine")
        ]
        for (idx, text) in labels.enumerated() {
            segmented.setLabel(text, forSegment: idx)
        }
    }

    func showAndFocus(tab: Int? = nil) {
        let alreadyVisible = window?.isVisible == true
        refreshChromeStrings()
        if let targetTab = tab, targetTab >= 0, targetTab < segmented.segmentCount {
            if segmented.selectedSegment != targetTab || !alreadyVisible {
                segmented.selectedSegment = targetTab
                renderCurrentTab()
            }
        } else if !alreadyVisible {
            reloadData()
        }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func reloadData() {
        refreshChromeStrings()
        renderCurrentTab()
    }

    @objc private func tabChanged() {
        renderCurrentTab()
    }

    private func renderCurrentTab() {
        pageContainer.subviews.forEach { $0.removeFromSuperview() }
        let page: NSView
        switch segmented.selectedSegment {
        case 0: page = buildGeneralPage()
        case 1: page = buildContextMenuPage()
        case 2: page = buildToolsPage()
        case 3: page = buildWindowPage()
        default: page = buildAIPage()
        }
        page.translatesAutoresizingMaskIntoConstraints = false
        pageContainer.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: pageContainer.topAnchor),
            page.leadingAnchor.constraint(equalTo: pageContainer.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: pageContainer.trailingAnchor),
            page.bottomAnchor.constraint(equalTo: pageContainer.bottomAnchor)
        ])
    }

    // MARK: - Helper Card Builder

    private func makeCard(_ inner: NSView) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 11
        card.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.55).cgColor
        card.layer?.borderWidth = 0.6
        card.layer?.borderColor = NSColor.separatorColor.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -13)
        ])
        return card
    }

    // MARK: - Tab 1: 通用 / General

    private func buildGeneralPage() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 13

        // 权限状态卡片
        let statusGrid = NSStackView()
        statusGrid.orientation = .vertical
        statusGrid.alignment = .leading
        statusGrid.spacing = 10

        let extEnabled = prefsDelegate?.preferencesIsFinderExtensionEnabled() ?? false
        extStatusBadge.stringValue = extEnabled
            ? L("● 访达右键扩展：已启用", "● Finder Extension: Enabled")
            : L("○ 访达右键扩展：未启用", "○ Finder Extension: Disabled")
        extStatusBadge.textColor = extEnabled ? .systemGreen : .systemOrange
        extStatusBadge.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        extStatusBadge.lineBreakMode = .byTruncatingTail
        extStatusBadge.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let extBtnTitle = extEnabled ? L("打开扩展设置", "Extension Settings") : L("去打开", "Enable Now")
        let extRow = NSStackView(views: [extStatusBadge, NSView(), makeButton(extBtnTitle, action: #selector(openExtSettings))])
        extRow.orientation = .horizontal
        extRow.alignment = .centerY
        statusGrid.addArrangedSubview(extRow)
        extRow.widthAnchor.constraint(equalTo: statusGrid.widthAnchor).isActive = true

        let axEnabled = WindowManager.hasAccessibilityPermission
        axStatusBadge.stringValue = axEnabled
            ? L("● 辅助功能权限（窗口整理）：已授权", "● Accessibility (Window Manager): Granted")
            : L("○ 辅助功能权限（窗口整理）：未授权", "○ Accessibility (Window Manager): Not Granted")
        axStatusBadge.textColor = axEnabled ? .systemGreen : .secondaryLabelColor
        axStatusBadge.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        axStatusBadge.lineBreakMode = .byTruncatingTail
        axStatusBadge.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let axRow = NSStackView(views: [axStatusBadge, NSView(), makeButton(L("打开辅助功能设置", "Accessibility Settings"), action: #selector(openAxSettings))])
        axRow.orientation = .horizontal
        axRow.alignment = .centerY
        statusGrid.addArrangedSubview(axRow)
        axRow.widthAnchor.constraint(equalTo: statusGrid.widthAnchor).isActive = true

        let statusCard = makeCard(statusGrid)
        stack.addArrangedSubview(statusCard)
        statusCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // 行为偏好卡片
        let prefStack = NSStackView()
        prefStack.orientation = .vertical
        prefStack.alignment = .leading
        prefStack.spacing = 12

        // 界面语言选择（支持跟随系统 / 简体中文 / English，切换即刻生效）
        languagePopup.removeAllItems()
        let currentLang = ExternalToolManager.loadPreferences().effectiveAppLanguage
        for lang in AppLanguage.allCases {
            languagePopup.addItem(withTitle: lang.displayTitle)
            if lang == currentLang {
                languagePopup.selectItem(at: languagePopup.numberOfItems - 1)
            }
        }
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)

        let langLabel = NSTextField(labelWithString: L("界面语言 / Language：", "Language:"))
        langLabel.font = NSFont.systemFont(ofSize: 13)
        let langRow = NSStackView(views: [langLabel, languagePopup, NSView()])
        langRow.orientation = .horizontal
        langRow.alignment = .centerY
        prefStack.addArrangedSubview(langRow)
        langRow.widthAnchor.constraint(equalTo: prefStack.widthAnchor).isActive = true

        launchAtLoginCheck.title = L("开机自动启动 \(L10n.brandFullName)", "Launch \(L10n.brandEnglishName) at login")
        launchAtLoginCheck.target = self
        launchAtLoginCheck.action = #selector(toggleLaunchAtLogin)
        launchAtLoginCheck.state = (prefsDelegate?.preferencesIsLaunchAtLoginEnabled() ?? false) ? .on : .off
        launchAtLoginCheck.font = NSFont.systemFont(ofSize: 13)
        prefStack.addArrangedSubview(launchAtLoginCheck)

        autoUpdateCheck.title = L(
            "自动检查新版本（每日一次，仅查询 GitHub Releases）",
            "Check for updates daily (GitHub Releases only)"
        )
        autoUpdateCheck.target = self
        autoUpdateCheck.action = #selector(toggleAutoUpdate)
        autoUpdateCheck.state = ExternalToolManager.loadPreferences().effectiveAutoCheckUpdates ? .on : .off
        autoUpdateCheck.font = NSFont.systemFont(ofSize: 13)
        autoUpdateCheck.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let updateRow = NSStackView(views: [
            autoUpdateCheck,
            NSView(),
            makeButton(L("立即检查更新", "Check Now"), action: #selector(checkUpdatesNow))
        ])
        updateRow.orientation = .horizontal
        updateRow.alignment = .centerY
        prefStack.addArrangedSubview(updateRow)
        updateRow.widthAnchor.constraint(equalTo: prefStack.widthAnchor).isActive = true

        autoCopyOCRCheck.title = L(
            "识别图片文字后自动复制到剪贴板",
            "Auto-copy extracted image text to clipboard"
        )
        autoCopyOCRCheck.target = self
        autoCopyOCRCheck.action = #selector(toggleAutoCopyOCR)
        autoCopyOCRCheck.state = ExternalToolManager.loadPreferences().effectiveAutoCopyOCRResult ? .on : .off
        autoCopyOCRCheck.font = NSFont.systemFont(ofSize: 13)
        prefStack.addArrangedSubview(autoCopyOCRCheck)

        captureShortcutPopup.removeAllItems()
        let currentCap = ExternalToolManager.loadPreferences().effectiveCaptureShortcut
        for preset in CaptureShortcutPreset.allCases {
            captureShortcutPopup.addItem(withTitle: preset.displayTitle)
            if preset == currentCap {
                captureShortcutPopup.selectItem(at: captureShortcutPopup.numberOfItems - 1)
            }
        }
        captureShortcutPopup.target = self
        captureShortcutPopup.action = #selector(captureShortcutChanged)

        let capLabel = NSTextField(labelWithString: L("智能截图快捷键（默认生效）：", "Smart Screenshot Shortcut:"))
        capLabel.font = NSFont.systemFont(ofSize: 13)
        let capRow = NSStackView(views: [capLabel, captureShortcutPopup, NSView()])
        capRow.orientation = .horizontal
        capRow.alignment = .centerY
        prefStack.addArrangedSubview(capRow)
        capRow.widthAnchor.constraint(equalTo: prefStack.widthAnchor).isActive = true

        let tplLabel = makeSecondaryLabel(L(
            "自定义模板目录：放入任意文件即可在右键「新建文件」中显示",
            "Custom Templates: drop any file here to show under New File"
        ))
        let tplRow = NSStackView(views: [
            tplLabel,
            NSView(),
            makeButton(L("打开模板文件夹", "Open Folder"), action: #selector(openTemplates))
        ])
        tplRow.orientation = .horizontal
        tplRow.alignment = .centerY
        prefStack.addArrangedSubview(tplRow)
        tplRow.widthAnchor.constraint(equalTo: prefStack.widthAnchor).isActive = true

        let prefCard = makeCard(prefStack)
        stack.addArrangedSubview(prefCard)
        prefCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // 底部提示（自动换行不撑宽）
        let note = makeRichWrappingNote([
            (L("提示  ", "Tip  "), .systemBlue, .semibold),
            (L(
                "若本地重新编译升级后「辅助功能」开关已蓝但仍提示权限，请先关闭再重新打开该开关。",
                "After a local rebuild, if Accessibility appears enabled but still prompts, toggle it off and back on."
            ), .secondaryLabelColor, .regular)
        ], maxWidth: 584)
        stack.addArrangedSubview(note)

        stack.addArrangedSubview(NSView())
        return stack
    }

    // MARK: - Tab 2: 右键菜单自由开关 / Context Menu

    private func buildContextMenuPage() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10

        let intro = makeSecondaryLabel(L(
            "勾选需要在访达右键菜单中显示的项目，修改后立刻生效：",
            "Choose which items appear in the Finder right-click menu (takes effect immediately):"
        ))
        stack.addArrangedSubview(intro)

        let vis = ExternalToolManager.loadPreferences().effectiveMenuVisibility
        let items: [(key: String, title: String, desc: String, on: Bool)] = [
            ("copyPath",
             L("复制路径", "Copy Path"),
             L("单选、多选按行或空白处复制当前目录路径", "Copy selected file paths or current folder path"),
             vis.showCopyPath),
            ("newFile",
             L("新建文件", "New File"),
             L("自定义文件名、粘贴剪贴板存文件、快捷类型与自定义模板", "Custom filename, save clipboard as file, quick types & templates"),
             vis.showNewFile),
            ("ocr",
             L("识别图片文字（本地离线 OCR）", "Extract Text from Image (Offline OCR)"),
             L("仅在右键选中图片时显示在一级菜单，支持预览与导出", "Shown for images; extract text locally with preview & export"),
             vis.showOCR),
            ("moreCopy",
             L("更多复制（发给 AI）", "More Copy (For AI)"),
             L("合并复制代码、复制目录结构树、复制 @路径", "Pack code for AI, copy directory tree, or copy @path"),
             vis.showMoreCopy),
            ("openWith",
             L("在此处打开", "Open Here With"),
             L("使用本机真实应用图标一键打开终端、AI CLI 与 IDE", "Launch terminals, AI CLIs, and IDEs with native app icons"),
             vis.showOpenWith),
            ("fileInspector",
             L("查看大小与详情", "Size & Details"),
             L("查看精确大小、图片分辨率、SHA-256/MD5 及文件夹 Top 空间占用排行", "Exact size, image resolution, SHA-256/MD5 & folder top space usage"),
             vis.showFileInspector),
            ("toggleHidden",
             L("空白处右键「显示 / 隐藏隐藏文件」", "Show / Hide Hidden Files (Empty Space)"),
             L("一键切换显示或隐藏 .env、.git 等隐藏文件与文件夹", "One-click toggle for .env, .git and dotfiles in Finder"),
             vis.showToggleHiddenFiles),
            ("windowArrange",
             L("空白处右键「整理窗口」", "Arrange Windows (Empty Space)"),
             L("仅在桌面或访达空白处右键出现，不打扰具体文件右键", "Only shown on empty space to keep file menus clean"),
             vis.showWindowArrange),
            ("aiAssistant",
             L("右键「AI 助手」子菜单（需先在 AI 引擎中开启）", "AI Assistant Submenu (Requires AI Engine Enabled)"),
             L("选中文件/PDF/图片时提供 AI 速览、翻译、解释与批量智能重命名", "Summarize, translate, explain & smart batch rename files"),
             vis.showAIAssistant)
        ]

        let boxStack = NSStackView()
        boxStack.orientation = .vertical
        boxStack.alignment = .leading
        boxStack.spacing = 9
        menuCheckboxes.removeAll()

        for item in items {
            let row = NSStackView()
            row.orientation = .vertical
            row.alignment = .leading
            row.spacing = 2

            let cb = NSButton(checkboxWithTitle: item.title, target: self, action: #selector(menuVisibilityChanged))
            cb.state = item.on ? .on : .off
            cb.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
            cb.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            menuCheckboxes[item.key] = cb
            row.addArrangedSubview(cb)

            let sub = makeSecondaryLabel("      \(item.desc)")
            row.addArrangedSubview(sub)
            boxStack.addArrangedSubview(row)
        }

        // 用无边框轻量滚动卡片承载 9 项，确保中英文下绝不裁切或撑破窗口
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let docView = FlippedContainerView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        boxStack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(boxStack)
        NSLayoutConstraint.activate([
            boxStack.topAnchor.constraint(equalTo: docView.topAnchor, constant: 2),
            boxStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            boxStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            boxStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor, constant: -2),
            docView.widthAnchor.constraint(equalToConstant: 552)
        ])
        scroll.documentView = docView

        let card = makeCard(scroll)
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        card.heightAnchor.constraint(equalToConstant: 416).isActive = true

        stack.addArrangedSubview(NSView())
        return stack
    }

    // MARK: - Tab 3: 终端与应用 / Tools & Apps

    private func buildToolsPage() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12

        let tools = ExternalToolManager.loadCachedTools()
        let preferred = ExternalToolManager.resolvePreferredTerminal(from: tools)
        let terminals = tools.filter { $0.category == .terminal }

        let titleLbl = makeSectionTitle(L(
            "选择默认终端（用于启动 AI CLI）",
            "Default Terminal (for launching AI CLIs)"
        ))
        titleLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let termHeader = NSStackView(views: [
            titleLbl,
            NSView(),
            makeButton(L("刷新探测", "Refresh"), action: #selector(refreshTools)),
            makeButton(L("+ 添加自定义应用…", "+ Add Custom App…"), action: #selector(addCustomApp))
        ])
        termHeader.orientation = .horizontal
        termHeader.alignment = .centerY
        stack.addArrangedSubview(termHeader)
        termHeader.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        terminalsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        terminalsStack.orientation = .vertical
        terminalsStack.alignment = .leading
        terminalsStack.spacing = 8

        for term in terminals {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8

            let radio = NSButton(radioButtonWithTitle: "", target: self, action: #selector(selectTerminalRadio(_:)))
            radio.state = (term.id == preferred?.id) ? .on : .off
            radio.identifier = NSUserInterfaceItemIdentifier(term.id)
            row.addArrangedSubview(radio)

            let iv = NSImageView()
            let iconURL = ExternalToolManager.cachedIconURL(for: term.id)
            iv.image = NSImage(contentsOf: iconURL) ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
            iv.translatesAutoresizingMaskIntoConstraints = false
            iv.widthAnchor.constraint(equalToConstant: 20).isActive = true
            iv.heightAnchor.constraint(equalToConstant: 20).isActive = true
            row.addArrangedSubview(iv)

            let nameLabel = NSTextField(labelWithString: term.name)
            nameLabel.font = NSFont.systemFont(ofSize: 13, weight: term.id == preferred?.id ? .semibold : .regular)
            row.addArrangedSubview(nameLabel)

            let pathLabel = makeSecondaryLabel(term.targetPath)
            pathLabel.lineBreakMode = .byTruncatingMiddle
            row.addArrangedSubview(pathLabel)

            terminalsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(lessThanOrEqualToConstant: 556).isActive = true
        }

        let termCard = makeCard(terminalsStack)
        stack.addArrangedSubview(termCard)
        termCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let prefs = ExternalToolManager.loadPreferences()
        let editorsCount = tools.filter { $0.category == .editor }.count
        let cliCount = tools.filter { $0.category == .aiCLI }.count
        let statsNote = makeRichWrappingNote([
            (L(
                "当前共识别 \(terminals.count) 个终端、\(cliCount) 个 AI CLI、\(editorsCount) 个编辑器/IDE（均自动提取本机真实图标）。",
                "Detected \(terminals.count) terminal(s), \(cliCount) AI CLI(s), and \(editorsCount) editor/IDE(s) with native app icons."
            ), .secondaryLabelColor, .regular)
        ], maxWidth: 584)
        stack.addArrangedSubview(statsNote)

        if !prefs.customApps.isEmpty {
            customAppsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            customAppsStack.orientation = .vertical
            customAppsStack.alignment = .leading
            customAppsStack.spacing = 6

            for entry in prefs.customApps {
                let role = entry.category == .terminal ? L("终端", "Terminal") : L("编辑器/应用", "Editor/App")
                let rmBtn = makeButton(L("移除", "Remove"), action: #selector(removeCustomEntry(_:)))
                rmBtn.identifier = NSUserInterfaceItemIdentifier(entry.id)
                let entryLabel = NSTextField(labelWithString: "\(entry.name) (\(role))")
                entryLabel.lineBreakMode = .byTruncatingTail
                entryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                let row = NSStackView(views: [entryLabel, NSView(), rmBtn])
                row.orientation = .horizontal
                row.alignment = .centerY
                customAppsStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: customAppsStack.widthAnchor).isActive = true
            }
            let customCard = makeCard(customAppsStack)
            stack.addArrangedSubview(customCard)
            customCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        stack.addArrangedSubview(NSView())
        return stack
    }

    // MARK: - Tab 4: 窗口整理 / Windows

    private func buildWindowPage() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14

        let prefs = ExternalToolManager.loadPreferences()
        let currentGap = Int(prefs.effectiveWindowGap)

        let ctrlStack = NSStackView()
        ctrlStack.orientation = .vertical
        ctrlStack.alignment = .leading
        ctrlStack.spacing = 12

        hotkeysCheck.title = L("启用全局窗口快捷键 (⌃⌥…)", "Enable Global Window Hotkeys (⌃⌥…)")
        hotkeysCheck.target = self
        hotkeysCheck.action = #selector(toggleHotkeys)
        hotkeysCheck.state = WindowManager.shared.hotkeysEnabled ? .on : .off
        hotkeysCheck.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        ctrlStack.addArrangedSubview(hotkeysCheck)

        gapSlider.doubleValue = Double(currentGap)
        gapSlider.numberOfTickMarks = 9
        gapSlider.allowsTickMarkValuesOnly = true
        gapSlider.target = self
        gapSlider.action = #selector(gapSliderChanged)
        gapValueLabel.stringValue = "\(currentGap) px"
        gapValueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)

        let gapRow = NSStackView(views: [
            NSTextField(labelWithString: L("窗口呼吸间距：", "Window Gap:")),
            gapSlider,
            gapValueLabel
        ])
        gapRow.orientation = .horizontal
        gapRow.alignment = .centerY
        gapSlider.widthAnchor.constraint(equalToConstant: 240).isActive = true
        ctrlStack.addArrangedSubview(gapRow)

        let ctrlCard = makeCard(ctrlStack)
        stack.addArrangedSubview(ctrlCard)
        ctrlCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // 快捷操作（2×2 排列，中英文都不会横向溢出）+ 彩色快捷键速查
        let gridStack = NSStackView()
        gridStack.orientation = .vertical
        gridStack.alignment = .leading
        gridStack.spacing = 10

        gridStack.addArrangedSubview(makeSectionTitle(L(
            "快速触发与快捷键速查（开启全局快捷键后随时可用）",
            "Quick Actions & Shortcut Cheat Sheet"
        )))

        let row1Actions: [(WindowAction, String)] = [
            (.arrangeTwoLeftRight, L("双应用左右分屏 (⌃⌥H)", "Split Two Left / Right (⌃⌥H)")),
            (.arrangeTwoTopBottom, L("双应用上下分屏 (⌃⌥V)", "Split Two Top / Bottom (⌃⌥V)"))
        ]
        let row2Actions: [(WindowAction, String)] = [
            (.arrangeAutoTile, L("智能平铺 2~4 窗 (⌃⌥A)", "Auto Tile 2–4 Windows (⌃⌥A)")),
            (.undoLastArrange, L("撤销上次整理 (⌃⌥Z)", "Undo Last Arrange (⌃⌥Z)"))
        ]

        for group in [row1Actions, row2Actions] {
            let btnRow = NSStackView()
            btnRow.orientation = .horizontal
            btnRow.spacing = 10
            for (act, label) in group {
                let b = makeButton(label, action: #selector(triggerWindowAction(_:)))
                b.identifier = NSUserInterfaceItemIdentifier(act.rawValue)
                btnRow.addArrangedSubview(b)
            }
            gridStack.addArrangedSubview(btnRow)
        }

        let cheat = makeRichWrappingNote([
            (L("单窗分屏  ", "Single Window  "), .systemBlue, .semibold),
            (L("⌃⌥← 左半屏 · ⌃⌥→ 右半屏 · ⌃⌥↑ 上半屏 · ⌃⌥↓ 下半屏\n",
               "⌃⌥← Left · ⌃⌥→ Right · ⌃⌥↑ Top · ⌃⌥↓ Bottom\n"), .secondaryLabelColor, .regular),
            (L("进阶布局  ", "Advanced  "), .systemPurple, .semibold),
            (L("⌃⌥↩︎ 铺满 · ⌃⌥C 居中 · ⌃⌥[ 左 2/3 · ⌃⌥] 右 1/3 · ⌃⌥1~4 四分屏 · ⌃⌥N 跨屏\n",
               "⌃⌥↩︎ Fill · ⌃⌥C Center · ⌃⌥[ Left 2/3 · ⌃⌥] Right 1/3 · ⌃⌥1–4 Quarters · ⌃⌥N Next Display\n"), .secondaryLabelColor, .regular),
            (L("智能截图  ", "Capture  "), .systemGreen, .semibold),
            (L("⌥S 全屏冻结框选（可在通用页切换） · ⌃⌥T 原位划区覆译（松手即翻） · ⌃⌥O 截图提字",
               "⌥S Freeze Screenshot (General tab) · ⌃⌥T Instant In-Place Translate · ⌃⌥O Capture & OCR"), .secondaryLabelColor, .regular)
        ], maxWidth: 556)
        gridStack.addArrangedSubview(cheat)

        let gridCard = makeCard(gridStack)
        stack.addArrangedSubview(gridCard)
        gridCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        stack.addArrangedSubview(NSView())
        return stack
    }

    // MARK: - Tab 5: AI 引擎 / AI Engine

    private func buildAIPage() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12

        var cfg = ExternalToolManager.loadPreferences().effectiveAIConfig
        let savedKey = AISecretStore.loadAPIKey() ?? ""
        let hasSavedKey = !savedKey.isEmpty
        if cfg.hasAPIKey != hasSavedKey {
            cfg.hasAPIKey = hasSavedKey
            var prefs = ExternalToolManager.loadPreferences()
            prefs.aiConfig = cfg
            ExternalToolManager.savePreferences(prefs)
        }
        aiSelectedMode = cfg.mode

        let formStack = NSStackView()
        formStack.orientation = .vertical
        formStack.alignment = .leading
        formStack.spacing = 11

        aiEnabledCheck.title = L(
            "启用 AI 增强（截图解释、PDF 速览、多轮追问、批量智能重命名）",
            "Enable AI Enhancement (Explain, PDF Summary, Follow-up Chat, Smart Rename)"
        )
        aiEnabledCheck.target = self
        aiEnabledCheck.action = #selector(aiToggleChanged)
        aiEnabledCheck.state = cfg.enabled ? .on : .off
        aiEnabledCheck.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        aiEnabledCheck.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        formStack.addArrangedSubview(aiEnabledCheck)

        aiModeSegmented.setLabel(L("API 接口（推荐 · ~1秒）", "API Endpoint (~1s)"), forSegment: 0)
        aiModeSegmented.setLabel(L("本机 CLI（免 Key · 常驻暖进程）", "Local CLI (No Key · Warm)"), forSegment: 1)
        aiModeSegmented.segmentStyle = .rounded
        aiModeSegmented.selectedSegment = (cfg.mode == .localCLI) ? 1 : 0
        aiModeSegmented.target = self
        aiModeSegmented.action = #selector(aiModeChanged)
        formStack.addArrangedSubview(makeFormRow(label: L("接入方式", "Mode"), control: aiModeSegmented))

        if cfg.mode == .api {
            aiPresetPopup.removeAllItems()
            for preset in AIProviderPreset.allCases {
                aiPresetPopup.addItem(withTitle: preset.displayTitle)
                if preset == cfg.preset {
                    aiPresetPopup.selectItem(at: aiPresetPopup.numberOfItems - 1)
                }
            }
            aiPresetPopup.target = self
            aiPresetPopup.action = #selector(aiPresetChanged)
            formStack.addArrangedSubview(makeFormRow(label: L("服务商预设", "Provider"), control: aiPresetPopup))

            aiBaseURLField.stringValue = cfg.baseURL
            aiBaseURLField.placeholderString = L("例如 https://api.deepseek.com", "e.g. https://api.deepseek.com")
            aiBaseURLField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            formStack.addArrangedSubview(makeFormRow(label: "API Base URL", control: aiBaseURLField))

            aiModelCombo.isEditable = true
            aiModelCombo.completes = true
            aiModelCombo.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            reloadModelComboItems(for: cfg.preset, currentModel: cfg.model)
            formStack.addArrangedSubview(makeFormRow(label: L("模型名称", "Model"), control: aiModelCombo))

            aiAPIKeySecureField.stringValue = savedKey
            aiAPIKeyPlainField.stringValue = savedKey
            let keyPlaceholder = cfg.preset.requiresAPIKey
                ? L("粘贴你的 API Key（如 sk-...），仅存于本机 0600 私有目录", "Paste your API Key (sk-...), stored locally in 0600 private dir")
                : L("本地 Ollama 无需填写 API Key", "No API Key needed for local Ollama")
            aiAPIKeySecureField.placeholderString = keyPlaceholder
            aiAPIKeyPlainField.placeholderString = keyPlaceholder
            aiAPIKeySecureField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            aiAPIKeyPlainField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            aiAPIKeySecureField.isHidden = aiKeyRevealed
            aiAPIKeyPlainField.isHidden = !aiKeyRevealed

            let toggleEyeBtn = makeButton(aiKeyRevealed ? L("隐藏", "Hide") : L("显示", "Show"), action: #selector(aiToggleKeyVisibility))
            let clearKeyBtn = makeButton(L("清除", "Clear"), action: #selector(aiClearKeyAction))
            clearKeyBtn.isEnabled = hasSavedKey

            let keyControlRow = NSStackView(views: [aiAPIKeySecureField, aiAPIKeyPlainField, toggleEyeBtn, clearKeyBtn])
            keyControlRow.orientation = .horizontal
            keyControlRow.alignment = .centerY
            keyControlRow.spacing = 6
            formStack.addArrangedSubview(makeFormRow(label: "API Key", control: keyControlRow))

            aiVisionCheck.title = L(
                "启用多模态识图（支持 DeepSeek Flash / GPT / Qwen-VL / 豆包等图片输入）",
                "Enable Vision Input (for DeepSeek Flash / GPT / Gemini / Qwen-VL)"
            )
            aiVisionCheck.target = self
            aiVisionCheck.action = #selector(aiToggleChanged)
            aiVisionCheck.state = cfg.visionEnabled ? .on : .off
            aiVisionCheck.font = NSFont.systemFont(ofSize: 12)
            aiVisionCheck.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            formStack.addArrangedSubview(aiVisionCheck)
        } else {
            aiCLIPopup.removeAllItems()
            for cli in LocalAICLIProvider.allCases {
                let installed = ExternalToolManager.resolveLocalAICLIPath(for: cli) != nil
                let suffix = installed ? L(" ✓ 已安装", " ✓ Installed") : L("（未检测到）", " (Not found)")
                aiCLIPopup.addItem(withTitle: "\(cli.displayTitle)\(suffix)")
                if cli == cfg.localCLI {
                    aiCLIPopup.selectItem(at: aiCLIPopup.numberOfItems - 1)
                }
            }
            aiCLIPopup.target = self
            aiCLIPopup.action = #selector(aiCLIChanged)
            formStack.addArrangedSubview(makeFormRow(label: L("本机 CLI", "Local CLI"), control: aiCLIPopup))

            let detectedPath = ExternalToolManager.resolveLocalAICLIPath(for: cfg.localCLI)
            if let p = detectedPath, cfg.localCLIPath != p {
                cfg.localCLIPath = p
                var prefs = ExternalToolManager.loadPreferences()
                prefs.aiConfig = cfg
                ExternalToolManager.savePreferences(prefs)
            }
            aiCLIPathLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
            aiCLIPathLabel.lineBreakMode = .byTruncatingMiddle
            aiCLIPathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            if let p = detectedPath {
                aiCLIPathLabel.textColor = .systemGreen
                aiCLIPathLabel.stringValue = L("● 已就绪：\(p)", "● Ready: \(p)")
            } else {
                aiCLIPathLabel.textColor = .systemOrange
                aiCLIPathLabel.stringValue = L(
                    "○ 未检测到 \(cfg.localCLI.binaryName)，请确认已安装并在终端登录",
                    "○ \(cfg.localCLI.binaryName) not found in PATH. Install and sign in via terminal."
                )
            }
            let redetectBtn = makeButton(L("重新探测", "Detect"), action: #selector(aiRedetectCLI))
            let cliStatusRow = NSStackView(views: [aiCLIPathLabel, NSView(), redetectBtn])
            cliStatusRow.orientation = .horizontal
            cliStatusRow.alignment = .centerY
            formStack.addArrangedSubview(makeFormRow(label: L("检测状态", "Status"), control: cliStatusRow))

            let cliNote = makeRichWrappingNote([
                (L("• 免 Key 复用订阅：", "• Reuse Local Subscription: "), .systemBlue, .semibold),
                (L("调用官方公开非交互 CLI（agy / claude / codex），自动遵循系统代理与直连白名单。\n",
                   "Uses official non-interactive CLIs (agy / claude / codex) and honors macOS proxy & bypass rules.\n"), .secondaryLabelColor, .regular),
                (L("• 常驻暖进程加速：", "• Warm Session Acceleration: "), .systemGreen, .semibold),
                (L("Antigravity (agy) 已启用 ", "Antigravity (agy) uses "), .secondaryLabelColor, .regular),
                (L("双向 stream-json 常驻会话", "persistent stream-json sessions"), .systemGreen, .semibold),
                (L("（仅首次预热，后续每轮约 ", " (~2s streaming after warm-up, "), .secondaryLabelColor, .regular),
                (L("~2 秒流式出字", "auto-sleeps after 12 min idle"), .systemGreen, .semibold),
                (L("，空闲 12 分钟自动休眠释放内存）。", " to save memory)."), .secondaryLabelColor, .regular)
            ], maxWidth: 556)
            formStack.addArrangedSubview(cliNote)
        }

        let saveBtn = NSButton(title: L("保存配置", "Save"), target: self, action: #selector(aiSaveAction))
        saveBtn.bezelStyle = .rounded
        saveBtn.controlSize = .regular

        let testBtn = NSButton(title: L("测试连接", "Test Connection"), target: self, action: #selector(aiTestConnectionAction))
        testBtn.bezelStyle = .rounded
        testBtn.controlSize = .regular
        self.aiTestButton = testBtn

        aiTestStatusLabel.font = NSFont.systemFont(ofSize: 12)
        aiTestStatusLabel.lineBreakMode = .byTruncatingTail
        aiTestStatusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        updateAIStatusBadge(for: cfg)

        let actionRow = NSStackView(views: [saveBtn, testBtn, aiTestStatusLabel])
        actionRow.orientation = .horizontal
        actionRow.alignment = .centerY
        actionRow.spacing = 10
        formStack.addArrangedSubview(actionRow)
        actionRow.widthAnchor.constraint(equalTo: formStack.widthAnchor).isActive = true

        let card = makeCard(formStack)
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let tip = makeRichWrappingNote([
            (L("解锁能力  ", "Features  "), .systemPurple, .semibold),
            (L("截图工具条亮出「AI 解释」并支持多轮追问；OCR 窗口亮出「转 MD」；访达右键亮出「AI 助手 ▸ 速览 / 翻译 / 解释 / 批量智能重命名」。\n",
               "Unlocks AI Explain with follow-up chat on screenshots, Markdown cleanup in OCR, and AI Assistant in Finder right-click.\n"), .secondaryLabelColor, .regular),
            (L("隐私承诺  ", "Privacy  "), .systemGreen, .semibold),
            (L("API Key 仅存于本机 ", "API Keys stay in a local "), .secondaryLabelColor, .regular),
            (L("0600 私有目录", "0600 private directory"), .labelColor, .medium),
            (L("；.env / .key / .pem 等密钥文件默认自动拦截，绝不上传云端。", "; .env / .key / .pem files are blocked automatically."), .secondaryLabelColor, .regular)
        ], maxWidth: 584)
        stack.addArrangedSubview(tip)

        stack.addArrangedSubview(NSView())
        return stack
    }

    private func makeRichWrappingNote(
        _ segments: [(String, NSColor, NSFont.Weight)],
        maxWidth: CGFloat
    ) -> NSTextField {
        let attr = NSMutableAttributedString()
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 4
        para.lineBreakMode = .byWordWrapping

        for (text, color, weight) in segments {
            attr.append(NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: weight),
                .foregroundColor: color,
                .paragraphStyle: para
            ]))
        }

        let tf = NSTextField(wrappingLabelWithString: "")
        tf.attributedStringValue = attr
        tf.isEditable = false
        tf.isSelectable = false
        tf.drawsBackground = false
        tf.isBordered = false
        tf.preferredMaxLayoutWidth = maxWidth
        tf.translatesAutoresizingMaskIntoConstraints = false
        tf.widthAnchor.constraint(lessThanOrEqualToConstant: maxWidth).isActive = true
        return tf
    }

    private func reloadModelComboItems(for preset: AIProviderPreset, currentModel: String) {
        aiModelCombo.removeAllItems()
        aiModelCombo.addItems(withObjectValues: preset.recommendedModels)
        aiModelCombo.placeholderString = preset.modelPlaceholder
        aiModelCombo.stringValue = currentModel
    }

    private func updateAIStatusBadge(for cfg: AIConfig) {
        if cfg.isReady {
            aiTestStatusLabel.textColor = .systemGreen
            aiTestStatusLabel.stringValue = L("● 已就绪（\(cfg.activeDisplayName)）", "● Ready (\(cfg.activeDisplayName))")
        } else if !cfg.enabled {
            aiTestStatusLabel.textColor = .secondaryLabelColor
            aiTestStatusLabel.stringValue = L("○ 未开启（零网络请求）", "○ Off (zero network calls)")
        } else if cfg.mode == .localCLI {
            aiTestStatusLabel.textColor = .systemOrange
            aiTestStatusLabel.stringValue = L("○ 未检测到所选本机 CLI", "○ Selected local CLI not found")
        } else {
            aiTestStatusLabel.textColor = .systemOrange
            aiTestStatusLabel.stringValue = L("○ 请补全 Base URL、模型与 Key", "○ Complete Base URL, model & key")
        }
    }

    private func makeFormRow(label: String, control: NSView) -> NSView {
        let lbl = NSTextField(labelWithString: label)
        lbl.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        lbl.alignment = .right
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.widthAnchor.constraint(equalToConstant: 96).isActive = true

        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [lbl, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: 556).isActive = true
        return row
    }

    // MARK: - Actions

    @objc private func openExtSettings() { prefsDelegate?.preferencesOpenExtensionsSettings() }

    @objc private func openAxSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openTemplates() { prefsDelegate?.preferencesOpenTemplatesFolder() }

    @objc private func openGitHubRepo() {
        if let url = URL(string: AppConfig.githubRepoURL) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openSponsorWindow() {
        SponsorWindowController.shared.show()
    }

    @objc private func languageChanged() {
        let idx = languagePopup.indexOfSelectedItem
        guard idx >= 0, idx < AppLanguage.allCases.count else { return }
        let chosen = AppLanguage.allCases[idx]
        var prefs = ExternalToolManager.loadPreferences()
        prefs.appLanguage = chosen
        ExternalToolManager.savePreferences(prefs)
        refreshChromeStrings()
        renderCurrentTab()
        prefsDelegate?.preferencesDidChangeSettings()
        ToastHUD.shared.show(
            message: L("语言已切换为 \(chosen.displayTitle)", "Language set to \(chosen.displayTitle)"),
            symbol: "globe",
            tint: .systemBlue
        )
    }

    @objc private func toggleLaunchAtLogin() {
        prefsDelegate?.preferencesToggleLaunchAtLogin()
        launchAtLoginCheck.state = (prefsDelegate?.preferencesIsLaunchAtLoginEnabled() ?? false) ? .on : .off
    }

    @objc private func toggleAutoUpdate() {
        var prefs = ExternalToolManager.loadPreferences()
        prefs.autoCheckUpdates = (autoUpdateCheck.state == .on)
        ExternalToolManager.savePreferences(prefs)
    }

    @objc private func toggleAutoCopyOCR() {
        var prefs = ExternalToolManager.loadPreferences()
        prefs.autoCopyOCRResult = (autoCopyOCRCheck.state == .on)
        ExternalToolManager.savePreferences(prefs)
    }

    @objc private func checkUpdatesNow() {
        prefsDelegate?.preferencesCheckUpdates()
    }

    @objc private func captureShortcutChanged() {
        let idx = captureShortcutPopup.indexOfSelectedItem
        guard idx >= 0, idx < CaptureShortcutPreset.allCases.count else { return }
        let chosen = CaptureShortcutPreset.allCases[idx]
        var prefs = ExternalToolManager.loadPreferences()
        prefs.captureShortcut = chosen
        ExternalToolManager.savePreferences(prefs)
        WindowManager.shared.applyCaptureShortcut(chosen)
        prefsDelegate?.preferencesDidChangeSettings()
        ToastHUD.shared.show(
            message: chosen == .disabled
                ? L("已关闭截图快捷键", "Screenshot shortcut disabled")
                : L("智能截图快捷键已设为 \(chosen.shortBadge)", "Screenshot shortcut set to \(chosen.shortBadge)"),
            symbol: "camera.viewfinder",
            tint: .systemBlue
        )
    }

    @objc private func menuVisibilityChanged() {
        var prefs = ExternalToolManager.loadPreferences()
        prefs.menuVisibility = MenuVisibility(
            showCopyPath: menuCheckboxes["copyPath"]?.state == .on,
            showNewFile: menuCheckboxes["newFile"]?.state == .on,
            showOCR: menuCheckboxes["ocr"]?.state == .on,
            showMoreCopy: menuCheckboxes["moreCopy"]?.state == .on,
            showOpenWith: menuCheckboxes["openWith"]?.state == .on,
            showWindowArrange: menuCheckboxes["windowArrange"]?.state == .on,
            showToggleHiddenFiles: menuCheckboxes["toggleHidden"]?.state == .on,
            showAIAssistant: menuCheckboxes["aiAssistant"]?.state == .on,
            showFileInspector: menuCheckboxes["fileInspector"]?.state == .on
        )
        ExternalToolManager.savePreferences(prefs)
        prefsDelegate?.preferencesDidChangeSettings()
    }

    @objc private func selectTerminalRadio(_ sender: NSButton) {
        guard let termID = sender.identifier?.rawValue else { return }
        var prefs = ExternalToolManager.loadPreferences()
        prefs.preferredTerminalID = termID
        ExternalToolManager.savePreferences(prefs)
        prefsDelegate?.preferencesRefreshTools { [weak self] _ in
            self?.renderCurrentTab()
        }
    }

    @objc private func refreshTools() {
        prefsDelegate?.preferencesRefreshTools { [weak self] tools in
            self?.renderCurrentTab()
            ToastHUD.shared.show(
                message: L("已刷新 \(tools.count) 个开发工具", "Refreshed \(tools.count) tools"),
                symbol: "wrench.and.screwdriver.fill",
                tint: .systemOrange
            )
        }
    }

    @objc private func addCustomApp() {
        prefsDelegate?.preferencesAddCustomApp()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.renderCurrentTab()
        }
    }

    @objc private func removeCustomEntry(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        prefsDelegate?.preferencesRemoveCustomApp(id: id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.renderCurrentTab()
        }
    }

    @objc private func toggleHotkeys() {
        let nextEnabled = (hotkeysCheck.state == .on)
        if nextEnabled {
            _ = WindowManager.requestAccessibilityPermissionIfNeeded()
        }
        WindowManager.shared.setHotkeysEnabled(nextEnabled)
        var prefs = ExternalToolManager.loadPreferences()
        prefs.windowHotkeysEnabled = nextEnabled
        ExternalToolManager.savePreferences(prefs)
        prefsDelegate?.preferencesDidChangeSettings()
    }

    @objc private func gapSliderChanged() {
        let val = Int(gapSlider.doubleValue.rounded())
        gapValueLabel.stringValue = "\(val) px"
        var prefs = ExternalToolManager.loadPreferences()
        prefs.windowGap = Double(val)
        ExternalToolManager.savePreferences(prefs)
    }

    @objc private func triggerWindowAction(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let action = WindowAction(rawValue: raw) else { return }
        window?.orderOut(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            WindowManager.shared.perform(action)
        }
    }

    // MARK: - AI 引擎配置 Actions

    private func selectedAIPreset() -> AIProviderPreset {
        let idx = aiPresetPopup.indexOfSelectedItem
        guard idx >= 0, idx < AIProviderPreset.allCases.count else { return .deepseek }
        return AIProviderPreset.allCases[idx]
    }

    private func selectedLocalCLI() -> LocalAICLIProvider {
        let idx = aiCLIPopup.indexOfSelectedItem
        guard idx >= 0, idx < LocalAICLIProvider.allCases.count else { return .agy }
        return LocalAICLIProvider.allCases[idx]
    }

    private func currentTypedAPIKey() -> String {
        let active = aiKeyRevealed ? aiAPIKeyPlainField.stringValue : aiAPIKeySecureField.stringValue
        return active.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @discardableResult
    private func persistCurrentAIConfig(showToast: Bool) -> (AIConfig, String?) {
        var prefs = ExternalToolManager.loadPreferences()
        var cfg = prefs.effectiveAIConfig

        cfg.enabled = (aiEnabledCheck.state == .on)
        cfg.mode = aiSelectedMode

        var saveKeyOK = true
        if aiSelectedMode == .api {
            let preset = selectedAIPreset()
            cfg.preset = preset
            cfg.baseURL = aiBaseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            cfg.model = aiModelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            cfg.visionEnabled = (aiVisionCheck.state == .on)

            let typedKey = currentTypedAPIKey()
            saveKeyOK = AISecretStore.saveAPIKey(typedKey)
            aiAPIKeySecureField.stringValue = typedKey
            aiAPIKeyPlainField.stringValue = typedKey
        } else {
            let cli = selectedLocalCLI()
            cfg.localCLI = cli
            cfg.localCLIPath = ExternalToolManager.resolveLocalAICLIPath(for: cli)
        }

        let effectiveKey = AISecretStore.loadAPIKey()
        cfg.hasAPIKey = (effectiveKey != nil)

        prefs.aiConfig = cfg
        ExternalToolManager.savePreferences(prefs)
        if cfg.isReady && cfg.mode == .localCLI && cfg.localCLI == .agy {
            AgyWarmSession.shared.prewarmIfConfigured()
        } else {
            AgyWarmSession.shared.shutdown()
        }
        prefsDelegate?.preferencesDidChangeSettings()
        updateAIStatusBadge(for: cfg)

        if showToast {
            if !saveKeyOK {
                ToastHUD.shared.show(
                    message: L("保存 API Key 失败", "Failed to save API Key"),
                    subtitle: L("无法写入私有凭据目录，请检查磁盘权限", "Could not write to private credential folder"),
                    symbol: "exclamationmark.triangle.fill",
                    tint: .systemOrange
                )
            } else {
                ToastHUD.shared.show(
                    message: cfg.isReady ? L("AI 引擎配置已保存并就绪", "AI Engine Saved & Ready") : L("AI 配置已保存", "AI Settings Saved"),
                    subtitle: cfg.isReady
                        ? L("当前引擎：\(cfg.activeDisplayName)", "Active: \(cfg.activeDisplayName)")
                        : (cfg.enabled ? L("请补全必填项后生效", "Complete required fields to activate") : L("当前为关闭状态", "Currently disabled")),
                    symbol: "sparkles",
                    tint: cfg.isReady ? .systemPurple : .systemBlue
                )
            }
        }
        return (cfg, effectiveKey)
    }

    @objc private func aiModeChanged() {
        _ = persistCurrentAIConfig(showToast: false)
        aiSelectedMode = (aiModeSegmented.selectedSegment == 1) ? .localCLI : .api
        var prefs = ExternalToolManager.loadPreferences()
        var cfg = prefs.effectiveAIConfig
        cfg.mode = aiSelectedMode
        if aiSelectedMode == .localCLI {
            cfg.localCLIPath = ExternalToolManager.resolveLocalAICLIPath(for: cfg.localCLI)
        }
        prefs.aiConfig = cfg
        ExternalToolManager.savePreferences(prefs)
        if cfg.isReady && cfg.mode == .localCLI && cfg.localCLI == .agy {
            AgyWarmSession.shared.prewarmIfConfigured()
        } else {
            AgyWarmSession.shared.shutdown()
        }
        prefsDelegate?.preferencesDidChangeSettings()
        renderCurrentTab()
    }

    @objc private func aiPresetChanged() {
        let preset = selectedAIPreset()
        if !preset.defaultBaseURL.isEmpty {
            aiBaseURLField.stringValue = preset.defaultBaseURL
        }
        reloadModelComboItems(for: preset, currentModel: preset.defaultModel)
        let placeholder = preset.requiresAPIKey
            ? L("粘贴你的 API Key（如 sk-...），仅存于本机 0600 私有目录", "Paste your API Key (sk-...), stored locally in 0600 private dir")
            : L("本地 Ollama 无需填写 API Key", "No API Key needed for local Ollama")
        aiAPIKeySecureField.placeholderString = placeholder
        aiAPIKeyPlainField.placeholderString = placeholder
    }

    @objc private func aiCLIChanged() {
        let cli = selectedLocalCLI()
        var prefs = ExternalToolManager.loadPreferences()
        var cfg = prefs.effectiveAIConfig
        cfg.mode = .localCLI
        cfg.localCLI = cli
        cfg.localCLIPath = ExternalToolManager.resolveLocalAICLIPath(for: cli)
        prefs.aiConfig = cfg
        ExternalToolManager.savePreferences(prefs)
        if cfg.isReady && cfg.mode == .localCLI && cfg.localCLI == .agy {
            AgyWarmSession.shared.prewarmIfConfigured()
        } else {
            AgyWarmSession.shared.shutdown()
        }
        prefsDelegate?.preferencesDidChangeSettings()
        renderCurrentTab()
    }

    @objc private func aiRedetectCLI() {
        aiCLIChanged()
    }

    @objc private func aiToggleKeyVisibility() {
        let current = currentTypedAPIKey()
        aiKeyRevealed.toggle()
        aiAPIKeySecureField.stringValue = current
        aiAPIKeyPlainField.stringValue = current
        aiAPIKeySecureField.isHidden = aiKeyRevealed
        aiAPIKeyPlainField.isHidden = !aiKeyRevealed
        _ = AISecretStore.saveAPIKey(current)
        renderCurrentTab()
    }

    @objc private func aiToggleChanged() {
        _ = persistCurrentAIConfig(showToast: false)
    }

    @objc private func aiSaveAction() {
        _ = persistCurrentAIConfig(showToast: true)
    }

    @objc private func aiClearKeyAction() {
        AISecretStore.deleteAPIKey()
        aiAPIKeySecureField.stringValue = ""
        aiAPIKeyPlainField.stringValue = ""
        _ = persistCurrentAIConfig(showToast: false)
        ToastHUD.shared.show(message: L("已清除本地保存的 API Key", "Cleared saved API Key"), symbol: "trash", tint: .systemOrange)
        renderCurrentTab()
    }

    @objc private func aiTestConnectionAction() {
        let (cfg, key) = persistCurrentAIConfig(showToast: false)
        aiTestButton?.isEnabled = false
        aiTestStatusLabel.textColor = .secondaryLabelColor
        aiTestStatusLabel.stringValue = L("正在连接 \(cfg.activeDisplayName)…", "Connecting to \(cfg.activeDisplayName)…")

        AIClient.testConnection(config: cfg, apiKey: key) { [weak self] res in
            guard let self = self else { return }
            self.aiTestButton?.isEnabled = true
            self.aiTestStatusLabel.textColor = res.success ? .systemGreen : .systemOrange
            self.aiTestStatusLabel.stringValue = (res.success ? "● " : "⚠️ ") + res.message
        }
    }

    // MARK: - Small UI Helpers

    private func makeButton(_ title: String, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.controlSize = .small
        return b
    }

    private func makeSectionTitle(_ text: String) -> NSTextField {
        let tf = NSTextField(labelWithString: text)
        tf.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        tf.textColor = .labelColor
        tf.lineBreakMode = .byTruncatingTail
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return tf
    }

    private func makeSecondaryLabel(_ text: String) -> NSTextField {
        let tf = NSTextField(labelWithString: text)
        tf.font = NSFont.systemFont(ofSize: 11.5)
        tf.textColor = .secondaryLabelColor
        tf.lineBreakMode = .byTruncatingTail
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return tf
    }
}

private final class FlippedContainerView: NSView {
    override var isFlipped: Bool { true }
}

/// 极简原生毛玻璃「请作者喝杯咖啡」赞赏浮窗（零打扰，仅在用户主动点击时打开）
final class SponsorWindowController: NSWindowController {
    static let shared = SponsorWindowController()

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 356, height: 472),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.minSize = NSSize(width: 356, height: 472)
        win.maxSize = NSSize(width: 356, height: 472)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.hidesOnDeactivate = false
        win.level = .floating
        win.standardWindowButton(.miniaturizeButton)?.isHidden = true
        win.standardWindowButton(.zoomButton)?.isHidden = true

        super.init(window: win)
        buildUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        buildUI()
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildUI() {
        guard let win = window else { return }

        let root = NSVisualEffectView(frame: win.contentRect(forFrameRect: win.frame))
        root.material = .hudWindow
        root.blendingMode = .behindWindow
        root.state = .active
        win.contentView = root

        let titleLbl = NSTextField(labelWithString: L("请作者喝杯咖啡 ☕", "Buy the Author a Coffee ☕"))
        titleLbl.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        titleLbl.alignment = .center
        titleLbl.translatesAutoresizingMaskIntoConstraints = false

        let subLbl = NSTextField(wrappingLabelWithString: L(
            "\(L10n.brandFullName) 永久免费。如果它每天都在帮你省时间，欢迎微信扫码请作者喝杯咖啡，或在 GitHub 点个 Star 支持！",
            "\(L10n.brandEnglishName) is free to use. If it saves you time every day, feel free to scan via WeChat or star the repo on GitHub!"
        ))
        subLbl.font = NSFont.systemFont(ofSize: 12)
        subLbl.textColor = .secondaryLabelColor
        subLbl.alignment = .center
        subLbl.preferredMaxLayoutWidth = 304
        subLbl.translatesAutoresizingMaskIntoConstraints = false

        let qrCard = NSView()
        qrCard.wantsLayer = true
        qrCard.layer?.cornerRadius = 14
        qrCard.layer?.backgroundColor = NSColor.white.cgColor
        qrCard.layer?.borderWidth = 0.8
        qrCard.layer?.borderColor = NSColor.separatorColor.cgColor
        qrCard.layer?.masksToBounds = true
        qrCard.translatesAutoresizingMaskIntoConstraints = false

        let qrImageView = NSImageView()
        qrImageView.imageScaling = .scaleProportionallyUpOrDown
        qrImageView.translatesAutoresizingMaskIntoConstraints = false
        if let resURL = Bundle.main.url(forResource: "SponsorQR", withExtension: "jpg"),
           let img = NSImage(contentsOf: resURL) {
            qrImageView.image = img
        }
        qrCard.addSubview(qrImageView)

        let authorLbl = NSTextField(labelWithString: L(
            "作者：\(AppConfig.authorNameZh)  ·  抖音搜索「\(AppConfig.douyinName)」",
            "Author: \(AppConfig.authorNameEn)  ·  Douyin: \(AppConfig.douyinName)"
        ))
        authorLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        authorLbl.textColor = .labelColor
        authorLbl.alignment = .center
        authorLbl.lineBreakMode = .byTruncatingTail
        authorLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        authorLbl.translatesAutoresizingMaskIntoConstraints = false

        let copyDouyinBtn = NSButton(title: L("复制抖音名", "Copy Douyin"), target: self, action: #selector(copyDouyinAction))
        copyDouyinBtn.bezelStyle = .rounded
        copyDouyinBtn.controlSize = .regular

        let githubBtn = NSButton(title: L("GitHub 点 Star ⭐", "Star on GitHub ⭐"), target: self, action: #selector(openGitHubAction))
        githubBtn.bezelStyle = .rounded
        githubBtn.controlSize = .regular

        let btnRow = NSStackView(views: [copyDouyinBtn, githubBtn])
        btnRow.orientation = .horizontal
        btnRow.spacing = 10
        btnRow.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(titleLbl)
        root.addSubview(subLbl)
        root.addSubview(qrCard)
        root.addSubview(authorLbl)
        root.addSubview(btnRow)

        NSLayoutConstraint.activate([
            titleLbl.topAnchor.constraint(equalTo: root.topAnchor, constant: 26),
            titleLbl.centerXAnchor.constraint(equalTo: root.centerXAnchor),

            subLbl.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 8),
            subLbl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 26),
            subLbl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -26),

            qrCard.topAnchor.constraint(equalTo: subLbl.bottomAnchor, constant: 14),
            qrCard.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            qrCard.widthAnchor.constraint(equalToConstant: 252),
            qrCard.heightAnchor.constraint(equalToConstant: 252),

            qrImageView.topAnchor.constraint(equalTo: qrCard.topAnchor),
            qrImageView.leadingAnchor.constraint(equalTo: qrCard.leadingAnchor),
            qrImageView.trailingAnchor.constraint(equalTo: qrCard.trailingAnchor),
            qrImageView.bottomAnchor.constraint(equalTo: qrCard.bottomAnchor),

            authorLbl.topAnchor.constraint(equalTo: qrCard.bottomAnchor, constant: 14),
            authorLbl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            authorLbl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            btnRow.topAnchor.constraint(equalTo: authorLbl.bottomAnchor, constant: 14),
            btnRow.centerXAnchor.constraint(equalTo: root.centerXAnchor)
        ])
    }

    @objc private func copyDouyinAction() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(AppConfig.douyinName, forType: .string)
        ToastHUD.shared.show(
            message: L("已复制抖音名「\(AppConfig.douyinName)」", "Copied Douyin: \(AppConfig.douyinName)"),
            subtitle: L("去抖音搜索关注，获取最新更新动态", "Search on Douyin to follow updates"),
            symbol: "checkmark.circle.fill",
            tint: .systemGreen
        )
    }

    @objc private func openGitHubAction() {
        if let url = URL(string: AppConfig.githubRepoURL) {
            NSWorkspace.shared.open(url)
        }
    }
}
