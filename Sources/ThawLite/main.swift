import AppKit
import ServiceManagement

// ThawLite：把门图标左边的菜单栏图标藏起来，点一下门再显示。
// 原理：门左边紧挨着两个看不见的状态栏项（分隔符和补位项）。把它们撑宽，
// 它左边的图标就没有位置了，系统会把它们收起来；宽度恢复后图标就回来了。
// 不同 macOS 版本的具体宽度见 hiddenWidths。

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    // 同时新建的一组状态栏项，会按创建顺序从右往左紧挨着排（macOS 27.2 实测）。
    // 所以依次创建门、分隔符、补位项，排出来就是 [补位项][分隔符][门]。
    private let toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let divider = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    /// 看不见的补位项。和分隔符一起承担收起所需的宽度，门的宽度就永远不用变。
    private let extender = NSStatusBar.system.statusItem(withLength: 0)
    private let defaults = UserDefaults.standard
    private var isHidden = false
    private var autoHideTask: Task<Void, Never>?
    private var appsObservation: NSKeyValueObservation?
    private var revealTask: Task<Void, Never>?

    private var autoHideDelay: Int {
        get { defaults.object(forKey: "autoHideDelay") as? Int ?? 10 }
        set { defaults.set(newValue, forKey: "autoHideDelay") }
    }

    override init() {
        super.init()
        // 位置按这些名字保存。三项要一起新建才会挨在一起，
        // 所以加入补位项时，三个名字一起换成了新的。
        toggle.autosaveName = "ThawLite.Door"
        divider.autosaveName = "ThawLite.Divider"
        extender.autosaveName = "ThawLite.Extender"

        if let button = toggle.button {
            button.target = self
            button.action = #selector(toggleClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            // 收起时门图标会加宽，按下高亮会盖住一整段，所以不要高亮。
            (button.cell as? NSButtonCell)?.highlightsBy = []
        }
        // 分隔符和补位项都看不见：门本身就是边界，门左边的图标就是被隐藏的。
        // 收起时它们撑满了门左边的空白。在上面按下鼠标，macOS 27 会画一整段胶囊高亮：
        // 这是系统画的，按钮透明、禁用、窗口透明都去不掉（实测）。
        // 所以让这片空白有意义：点它就展开被隐藏的图标，图标正好滑进这片位置。
        divider.length = 0
        for button in [divider.button, extender.button].compactMap({ $0 }) {
            button.target = self
            button.action = #selector(hiddenAreaClicked)
            (button.cell as? NSButtonCell)?.highlightsBy = []
            button.alphaValue = 0
            button.setAccessibilityElement(false)
        }

        // 第一次运行时，把正在运行的 app 都记为"见过"。
        if defaults.stringArray(forKey: "seenApps") == nil {
            let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
            defaults.set(running, forKey: "seenApps")
        }
        // 只有菜单栏图标、没有程序坞图标的 app 启动时，系统不发 didLaunchApplication 通知，
        // 而它们恰恰是最常见的菜单栏 app。所以改为观察正在运行的 app 列表。
        appsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.new]) { [weak self] _, change in
            let ids = (change.newValue ?? []).compactMap(\.bundleIdentifier)
            guard !ids.isEmpty else { return }
            Task { @MainActor in self?.appsLaunched(ids) }
        }
        // 屏幕变了（接显示器、改分辨率），宽度要按新屏幕重新算。
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )

        show()
        hideWhenSettled()
    }

    // MARK: 边界情况

    /// macOS 会把新出现的菜单栏图标放在最左边，也就是隐藏区里。
    /// 不用权限就没法知道"出现了新图标"，所以退一步：
    /// 第一次见到某个 app 启动时展开一次，让它的新图标露出来。
    private func appsLaunched(_ ids: [String]) {
        guard var seen = defaults.stringArray(forKey: "seenApps") else { return }
        let new = ids.filter { !seen.contains($0) }
        guard !new.isEmpty else { return }
        seen.append(contentsOf: new)
        defaults.set(seen, forKey: "seenApps")
        // 有些 app 启动后过几秒才创建图标，所以至少展开 20 秒。
        if isHidden { show(minimumDelay: 20) }
    }

    @objc private func screensChanged() {
        guard isHidden else { return }
        show()
        hideWhenSettled()
    }

    /// 刚启动或屏幕刚变化时，状态栏项的位置还没排好，判断不了分隔符在哪边。
    /// 每半秒试一次，最多试 10 次；都不行就保持显示，交给自动收起以后再试。
    private func hideWhenSettled() {
        Task {
            for _ in 0 ..< 10 {
                try? await Task.sleep(for: .milliseconds(500))
                if isHidden || hide() { return }
            }
        }
    }

    /// 兜底：门图标被刘海或其他图标挤没时，在访达里再打开一次 ThawLite 就会全部展开。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return false
    }

    // MARK: 显示与隐藏

    private func show(minimumDelay: Int = 0) {
        autoHideTask?.cancel()
        isHidden = false
        apply(dividerLength: 0, extenderLength: 0, toggleWidth: nil,
              symbol: "door.left.hand.open", label: "隐藏菜单栏图标")
        scheduleAutoHide(minimumDelay: minimumDelay)
    }

    /// 返回 false 表示门左边没有分隔符（门被拖走了），没有隐藏。
    @discardableResult
    private func hide() -> Bool {
        // 没隐藏成功时不能取消自动收起，否则就再也不会自动收起了。
        guard
            let dividerFrame = divider.button?.window?.frame,
            let toggleFrame = toggle.button?.window?.frame,
            dividerFrame.minX <= toggleFrame.minX
        else { return false }
        autoHideTask?.cancel()

        // 两个看不见的项按位置分工：外侧的取半屏上限，紧挨门的那个补差额。
        // 紧挨门的项收起后还留在菜单栏上，占住空位，系统就不会在门旁边放「«」。
        // 补位项不在这一串里（被拖开了），就只能让门自己加宽来补：功能不受影响，只是切换时门会闪一下。
        // 看不见的项也占约 2pt，加上项间距实测相差 4pt；真实图标至少 16pt 宽，
        // 所以相差 8pt 以内就是紧挨着，中间不可能夹着别的图标。
        let extenderFrame = extender.button?.window?.frame
        let chained: Bool
        let outerX: CGFloat
        if let e = extenderFrame, e.minX < dividerFrame.minX {
            chained = dividerFrame.minX - e.minX <= 8 && toggleFrame.minX - dividerFrame.minX <= 8
            outerX = chained ? e.minX : dividerFrame.minX
        } else if let e = extenderFrame {
            chained = e.minX - dividerFrame.minX <= 8 && toggleFrame.minX - e.minX <= 8
            outerX = dividerFrame.minX
        } else {
            chained = false
            outerX = dividerFrame.minX
        }
        let screen = divider.button?.window?.screen ?? NSScreen.main
        let widths = Self.hiddenWidths(
            dividerX: outerX - (screen?.frame.minX ?? 0),
            narrowestScreen: NSScreen.screens.map(\.frame.width).min() ?? 0
        )
        let extra = widths.extra ?? 0
        let extenderIsOuter = chained && extenderFrame!.minX < dividerFrame.minX
        isHidden = true
        apply(dividerLength: extenderIsOuter ? extra : widths.divider,
              extenderLength: !chained ? 0 : extenderIsOuter ? widths.divider : extra,
              toggleWidth: chained || extra == 0 ? nil : extra + NSStatusItem.squareLength,
              symbol: "door.left.hand.closed", label: "显示隐藏的菜单栏图标")
        return true
    }

    /// 隐藏时外侧那一项要多宽，以及还差多少要由紧挨门的那一项补上（nil 表示不差）。
    ///
    /// macOS 26：分隔符设成 10000 宽，它左边的图标就被挤出屏幕。
    ///
    /// macOS 27（在 27.2 上实测）：
    /// - 宽度超过半个屏幕的状态栏项会被系统直接忽略，不起任何作用。
    /// - 放不下的图标会被系统从最左边开始收起来，几个状态栏项的宽度是加在一起算的。
    /// 所以外侧那一项取略小于半屏的宽度，不够的部分由紧挨门的那一项补上。
    /// 左边的空余空间不会超过这一组左边缘的 x 坐标，宽度加起来不小于这个值，
    /// 门左边的图标就一定放不下，会被收起来。
    /// 差额不会超过半屏（门本身也占宽度），所以补位项也不会超过上限。
    static func hiddenWidths(dividerX: CGFloat, narrowestScreen: CGFloat) -> (divider: CGFloat, extra: CGFloat?) {
        guard #available(macOS 27, *) else { return (10_000, nil) }
        let divider = (narrowestScreen / 2 - 10).rounded(.down)
        let shortfall = (dividerX - divider).rounded(.up)
        return (divider, shortfall > 0 ? shortfall : nil)
    }

    /// 分隔符和补位项什么都不画，宽度怎么变都看不见；门的宽度通常不变，所以不会动。
    /// 只有补位项被拖开、只能让门加宽时，门的宽度才会变。系统会给宽度变化做动画，
    /// 门的图标会跟着边缘移动，所以那时先把门设成透明，等动画结束再显示。
    private func apply(dividerLength: CGFloat, extenderLength: CGFloat, toggleWidth: CGFloat?, symbol: String, label: String) {
        revealTask?.cancel()
        let toggleLength = toggleWidth ?? NSStatusItem.squareLength
        let toggleResizes = toggle.length != toggleLength
        if toggleResizes { toggle.button?.alphaValue = 0 }

        divider.length = dividerLength
        extender.length = extenderLength
        toggle.length = toggleLength
        toggle.button?.image = Self.toggleImage(symbol: symbol, label: label, width: toggleWidth)

        guard toggleResizes else { return }
        revealTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(550))
            guard let self, !Task.isCancelled else { return }
            toggle.button?.alphaValue = 1
        }
    }

    /// width 为 nil 时就是普通图标；否则把图标画在这段宽度的最右边，左边留空。
    private static func toggleImage(symbol: String, label: String, width: CGFloat?) -> NSImage? {
        guard let symbolImage = NSImage(systemSymbolName: symbol, accessibilityDescription: label) else { return nil }
        guard let width else { return symbolImage }
        let size = symbolImage.size
        let padding = max(0, (NSStatusItem.squareLength - size.width) / 2)
        let image = NSImage(size: NSSize(width: width, height: size.height), flipped: false) { rect in
            symbolImage.draw(in: NSRect(x: rect.maxX - padding - size.width, y: 0, width: size.width, height: size.height))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = label
        return image
    }

    private func scheduleAutoHide(minimumDelay: Int = 0) {
        guard autoHideDelay > 0 else { return }
        let delay = max(autoHideDelay, minimumDelay)
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            while let self, !Task.isCancelled {
                // 鼠标还在菜单栏上，或者有菜单开着，说明用户正在用，等会儿再收。
                // 门被拖到隐藏区左边时 hide() 会失败，也过一会儿再试。
                if !Self.isMenuBarInUse(), self.hide() { return }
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

    // MARK: 点击与菜单

    @objc private func hiddenAreaClicked() {
        if isHidden { show() }
    }

    @objc private func toggleClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            // 自己在门图标下方弹出菜单。不用 statusItem.menu，
            // 否则门图标加宽时，系统会把整段宽度都画成高亮。
            guard let button = toggle.button else { return }
            let x = button.bounds.maxX - NSStatusItem.squareLength
            let y = button.isFlipped ? button.bounds.maxY + 6 : button.bounds.minY - 6
            makeMenu().popUp(positioning: nil, at: NSPoint(x: x, y: y), in: button)
        } else if isHidden {
            show()
        } else if !hide() {
            alert("门图标的位置不对", "门图标被拖到了隐藏区的左边。请按住 ⌘ 把门图标往右拖回去一点。")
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
        按住 ⌘ 拖动菜单栏图标，放到门图标左边的图标会被隐藏。
        左键点击门图标：显示或隐藏。右键点击：设置。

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
