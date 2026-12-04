import AppKit
import ServiceManagement

// ThawLite：把分隔符左边的菜单栏图标藏起来，点一下再显示。
// 原理：分隔符本身也是一个状态栏项，把它的宽度设成 10000，
// 它左边的图标就会被挤出屏幕；宽度恢复后图标就回来了。

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    // 新建的状态栏项会出现在已有项的左边，所以先建开关，再建分隔符。
    private let toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let divider = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let defaults = UserDefaults.standard
    private var isHidden = false
    private var autoHideTask: Task<Void, Never>?

    private var autoHideDelay: Int {
        get { defaults.object(forKey: "autoHideDelay") as? Int ?? 10 }
        set { defaults.set(newValue, forKey: "autoHideDelay") }
    }

    override init() {
        super.init()
        // 用户 ⌘ 拖动调整过的位置会按这两个名字保存下来。
        toggle.autosaveName = "ThawLiteToggle"
        divider.autosaveName = "ThawLiteDivider"

        if let button = toggle.button {
            button.target = self
            button.action = #selector(toggleClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        divider.button?.setAccessibilityLabel("ThawLite 分隔符")

        // 第一次运行时，把正在运行的 app 都记为"见过"。
        if defaults.stringArray(forKey: "seenApps") == nil {
            let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
            defaults.set(running, forKey: "seenApps")
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appLaunched(_:)),
            name: NSWorkspace.didLaunchApplicationNotification, object: nil
        )

        show()
        // 等状态栏项排好位置后再收起，否则判断不了分隔符在哪边。
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            hide()
        }
    }

    // MARK: 边界情况

    /// macOS 会把新出现的菜单栏图标放在最左边，也就是隐藏区里。
    /// 不用权限就没法知道"出现了新图标"，所以退一步：
    /// 第一次见到某个 app 启动时展开一次，让它的新图标露出来。
    @objc private func appLaunched(_ note: Notification) {
        guard
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let id = app.bundleIdentifier,
            var seen = defaults.stringArray(forKey: "seenApps"),
            !seen.contains(id)
        else { return }
        seen.append(id)
        defaults.set(seen, forKey: "seenApps")
        // 有些 app 启动后过几秒才创建图标，所以至少展开 20 秒。
        if isHidden { show(minimumDelay: 20) }
    }

    /// 兜底：箭头被刘海或其他图标挤没时，在访达里再打开一次 ThawLite 就会全部展开。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return false
    }

    // MARK: 显示与隐藏

    private func show(minimumDelay: Int = 0) {
        autoHideTask?.cancel()
        isHidden = false
        divider.length = NSStatusItem.variableLength
        divider.button?.image = Self.dividerImage
        setToggleImage("chevron.right", label: "隐藏菜单栏图标")
        scheduleAutoHide(minimumDelay: minimumDelay)
    }

    /// 返回 false 表示分隔符位置不对，没有隐藏。
    @discardableResult
    private func hide() -> Bool {
        autoHideTask?.cancel()
        // 分隔符跑到开关右边时，展开分隔符会把开关自己也挤出屏幕，这时保持显示。
        guard
            let dividerFrame = divider.button?.window?.frame,
            let toggleFrame = toggle.button?.window?.frame,
            dividerFrame.minX < toggleFrame.minX
        else { return false }

        isHidden = true
        divider.button?.image = nil
        divider.length = 10_000
        setToggleImage("chevron.left", label: "显示隐藏的菜单栏图标")
        return true
    }

    private func setToggleImage(_ symbol: String, label: String) {
        toggle.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    }

    private func scheduleAutoHide(minimumDelay: Int = 0) {
        guard autoHideDelay > 0 else { return }
        let delay = max(autoHideDelay, minimumDelay)
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            while let self, !Task.isCancelled {
                // 鼠标还在菜单栏上，或者有菜单开着，说明用户正在用，等会儿再收。
                if !Self.isMenuBarInUse() {
                    self.hide()
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private static func isMenuBarInUse() -> Bool {
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }),
           mouse.y >= screen.frame.maxY - NSStatusBar.system.thickness {
            return true
        }
        // 读窗口层级不需要屏幕录制权限。弹出菜单所在的层级就是 popUpMenu。
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { $0[kCGWindowLayer as String] as? Int == menuLevel }
    }

    private static let dividerImage: NSImage = {
        let image = NSImage(size: NSSize(width: 6, height: 16), flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 2, height: 12), xRadius: 1, yRadius: 1).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    // MARK: 点击与菜单

    @objc private func toggleClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            toggle.menu = makeMenu()
            toggle.button?.performClick(nil) // 菜单关闭后才返回
            toggle.menu = nil
        } else if isHidden {
            show()
        } else if !hide() {
            alert("分隔符位置不对", "竖线分隔符需要在箭头左边。请按住 ⌘ 把它拖到箭头左边。")
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()

        let autoHide = NSMenu()
        for (seconds, title) in [(0, "关闭"), (5, "5 秒"), (10, "10 秒"), (30, "30 秒")] {
            let item = autoHide.addItem(withTitle: title, action: #selector(setAutoHide(_:)), keyEquivalent: "")
            item.target = self
            item.tag = seconds
            item.state = seconds == autoHideDelay ? .on : .off
        }
        menu.addItem(withTitle: "自动收起", action: nil, keyEquivalent: "").submenu = autoHide

        let spacing = NSMenu()
        let current = Spacing.current
        for preset in Spacing.allCases {
            let item = spacing.addItem(withTitle: preset.title, action: #selector(setSpacing(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = preset == current ? .on : .off
        }
        menu.addItem(withTitle: "图标间距", action: nil, keyEquivalent: "").submenu = spacing

        let login = menu.addItem(withTitle: "开机启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off

        menu.addItem(.separator())
        menu.addItem(withTitle: "使用说明", action: #selector(showHelp), keyEquivalent: "").target = self
        menu.addItem(withTitle: "退出 ThawLite", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func setAutoHide(_ sender: NSMenuItem) {
        autoHideDelay = sender.tag
        if !isHidden { show() } // 按新的时长重新计时
    }

    @objc private func setSpacing(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let preset = Spacing(rawValue: raw) else { return }
        preset.apply()
        alert("图标间距已保存", "注销并重新登录后生效。")
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            alert("无法修改开机启动", error.localizedDescription)
        }
    }

    @objc private func showHelp() {
        alert("使用说明", """
        按住 ⌘ 拖动菜单栏图标，放到竖线分隔符左边的图标会被隐藏。
        左键点击箭头：显示或隐藏。右键点击：设置。

        常驻后台、永远不想看到的图标，可以在“系统设置 → 菜单栏”里直接关掉。
        """)
    }

    private func alert(_ title: String, _ message: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

/// 菜单栏图标间距。写的是系统偏好，等同于
/// `defaults -currentHost write -globalDomain NSStatusItemSpacing -int <值>`，
/// 各个 app 重新启动后才会读到新值，所以要注销一次。
enum Spacing: String, CaseIterable {
    case compact, medium, system

    var title: String {
        switch self {
        case .compact: "紧凑"
        case .medium: "适中"
        case .system: "系统默认"
        }
    }

    /// nil 表示删除这两个键，恢复系统默认值（16）。
    private var value: Int? {
        switch self {
        case .compact: 4
        case .medium: 10
        case .system: nil
        }
    }

    private static let keys = ["NSStatusItemSpacing", "NSStatusItemSelectionPadding"]

    static var current: Spacing? {
        let stored = CFPreferencesCopyValue(
            keys[0] as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost
        ) as? Int
        return allCases.first { $0.value == stored }
    }

    func apply() {
        for key in Self.keys {
            CFPreferencesSetValue(
                key as CFString, value as CFNumber?,
                kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost
            )
        }
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = Controller()
app.delegate = controller
app.run()
