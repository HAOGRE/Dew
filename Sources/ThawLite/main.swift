import AppKit
import ServiceManagement

// ThawLite：把门图标左边的菜单栏图标藏起来，点一下门再显示。
//
// 原理：门左边紧挨着几个看不见的状态栏项（补位项）。收起时把它们撑宽，
// 它们左边的图标就没有位置了，系统会把这些图标收起来；宽度恢复成 0，图标就回来了。
// 门的宽度从不改变，所以切换时门不动也不闪，只有被隐藏的图标滑进滑出。
// 每个补位项要多宽见 fillerWidths。

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    // 同时新建的一组状态栏项，系统会按创建顺序从右往左紧挨着排（macOS 27.2 实测）。
    // 所以先建门，再建补位项，排出来就是 [补位项3][补位项2][补位项1][补位项0][门]。
    private let toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    /// 门图标画在这里而不是 button.image：这样开门关门时两张图能交叉淡化，而不是一下跳变。
    private let doorView = NSImageView()
    /// 看不见的补位项。macOS 27 上每项不能超过半个屏幕宽（见 fillerWidths），
    /// 4 项能覆盖最宽屏幕不超过最窄屏幕约两倍的多显示器组合。
    /// 项数不能运行时再加：后加的项会排到最左边，不和门挨着。每项展开时占约 4pt，所以也不宜更多。
    private let fillers = (0 ..< 4).map { _ in NSStatusBar.system.statusItem(withLength: 0) }
    private let defaults = UserDefaults.standard
    private var isHidden = false
    private var autoHideTask: Task<Void, Never>?
    private var appsObservation: NSKeyValueObservation?
    private var hint: (popover: NSPopover, monitors: [Any])?
    /// 上次收起时用到的补位项，以及它们左边缘到门左边缘的距离（展开时测的）。
    /// 门的位置在收起前后不变，有了这两个值，收起状态下也能直接重算宽度，不用先展开。
    private var lastChain: (indices: [Int], span: CGFloat)?

    private var autoHideDelay: Int {
        get { defaults.object(forKey: "autoHideDelay") as? Int ?? 10 }
        set { defaults.set(newValue, forKey: "autoHideDelay") }
    }

    override init() {
        super.init()
        // 位置按这些名字保存。整组都是新名字时，系统才会把它们挨着排；
        // 只换一部分，沿用旧名字的项会回到原来的位置，和新项分开（实测）。
        // 所以改变项数时，要改 layout，让所有名字一起换新。
        let layout = "ThawLite.v4"
        toggle.autosaveName = "\(layout).Door"
        for (index, filler) in fillers.enumerated() {
            filler.autosaveName = "\(layout).Filler\(index)"
        }

        if let button = toggle.button {
            button.target = self
            button.action = #selector(toggleClicked)
            // 和 Thaw 一样，左键按下就响应，右键松开时弹菜单。
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
            doorView.imageScaling = .scaleNone
            doorView.translatesAutoresizingMaskIntoConstraints = false
            doorView.setAccessibilityElement(false)
            button.addSubview(doorView)
            NSLayoutConstraint.activate([
                doorView.centerXAnchor.constraint(equalTo: button.centerXAnchor),
                doorView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            ])
        }
        // 收起时补位项撑满了门左边的空白。在上面按下鼠标，macOS 27 会画一整段胶囊高亮：
        // 这是系统画的，按钮透明、禁用、窗口透明都去不掉（实测）。
        // 所以让这片空白有意义：点它就展开被隐藏的图标，图标正好滑进这片位置。
        for button in fillers.compactMap(\.button) {
            button.target = self
            button.action = #selector(hiddenAreaClicked)
            (button.cell as? NSButtonCell)?.highlightsBy = []
            button.alphaValue = 0
            button.setAccessibilityElement(false)
        }

        // 第一次运行时，把正在运行的 app 都记为"见过"。
        let isFirstRun = defaults.stringArray(forKey: "seenApps") == nil
        if isFirstRun {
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
        // 第一次运行时整组是新建的，会排在所有图标的左边，什么都还没隐藏，告诉用户下一步做什么。
        if isFirstRun {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5)) // 等门在菜单栏上排好
                self?.showHint("""
                按住 ⌘，把不常用的菜单栏图标拖到门的左边，
                它们就会被藏起来。

                点门：显示或隐藏　右键点门：设置
                """)
            }
        }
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

    /// 屏幕变了，宽度要按新屏幕重新算。收起状态下原地重算，不先展开，被隐藏的图标就不会闪出来。
    /// 系统排好菜单栏要一点时间，所以稍后再算一次。
    @objc private func screensChanged() {
        guard isHidden else { return }
        Task { [weak self] in
            for delay in [200, 800] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, isHidden else { return }
                if !recollapse() {
                    show()
                    hideWhenSettled()
                    return
                }
            }
        }
    }

    /// 刚启动或屏幕刚变化时，状态栏项的位置还没排好，判断不了补位项在哪边。
    /// 前 5 秒每 0.1 秒试一次，排好就立刻收起，被隐藏的图标露出的时间最短；
    /// 之后每 2 秒再试，不放弃，否则系统慢一点图标就会一直露着。用户手动展开（show）会取消它。
    private func hideWhenSettled() {
        autoHideTask?.cancel()
        autoHideTask = Task { [weak self] in
            for attempt in 0... {
                try? await Task.sleep(for: .milliseconds(attempt < 50 ? 100 : 2000))
                guard let self, !Task.isCancelled else { return }
                if isHidden || hide() { return }
            }
        }
    }

    /// 兜底：门被刘海或其他图标挤没时，在访达里再打开一次 ThawLite 就会全部展开。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return false
    }

    // MARK: 显示与隐藏

    private func show(minimumDelay: Int = 0) {
        autoHideTask?.cancel()
        isHidden = false
        apply(fillerLengths: fillers.map { _ in 0 }, symbol: "door.left.hand.open", label: "隐藏菜单栏图标")
        scheduleAutoHide(minimumDelay: minimumDelay)
    }

    /// 返回 false 表示门左边没有补位项（门被拖到了它们左边），没有隐藏。
    @discardableResult
    private func hide(userInitiated: Bool = false) -> Bool {
        // 没隐藏成功时不能取消自动收起，否则就再也不会自动收起了。
        guard let toggleFrame = toggle.button?.window?.frame else { return false }

        // 从门往左找最近的补位项，再从它往左找一个挨一个的补位项。看不见的项占约 2pt，
        // 加上间距实测相差 4pt；真实图标至少 16pt 宽，所以相差 8pt 以内就是紧挨着，中间不可能夹着别的图标。
        let leftOfDoor = fillers.indices
            .compactMap { index in fillers[index].button?.window.map { (index: index, frame: $0.frame) } }
            .filter { $0.frame.minX < toggleFrame.minX }
            .sorted { $0.frame.minX > $1.frame.minX }
        guard let nearest = leftOfDoor.first else { return false }
        var chain = [nearest]
        for entry in leftOfDoor.dropFirst() {
            guard let last = chain.last, last.frame.minX - entry.frame.minX <= 8 else { break }
            chain.append(entry)
        }
        // 刚创建、还没排进菜单栏的项，窗口宽度是 0，这时位置不可信。
        guard toggleFrame.width > 0, chain.allSatisfy({ $0.frame.width > 0 }) else { return false }
        autoHideTask?.cancel()
        lastChain = (chain.map(\.index), toggleFrame.minX - (chain.last?.frame.minX ?? toggleFrame.minX))
        collapse()

        // ⌘ 拖图标时在门的左半边松手，系统会把它插在补位项和门之间（实测）。
        // 它左边的图标照样会藏起来，它自己留在门旁边。没法替用户挪动别的 app 的图标，只能告诉用户。
        if userInitiated, toggleFrame.minX - nearest.frame.minX > 8 {
            showHint("门左边紧挨着的图标没有藏起来。\n按住 ⌘ 把它再往左拖一点就好。")
        }
        return true
    }

    /// 收起状态下按当前屏幕重算宽度。返回 false 表示没法原地重算（比如门不见了）。
    private func recollapse() -> Bool {
        guard lastChain != nil, let frame = toggle.button?.window?.frame, frame.width > 0 else { return false }
        collapse()
        return true
    }

    /// 按 lastChain 和门现在的位置，算出各补位项的宽度并收起。
    private func collapse() {
        guard let lastChain, let toggleFrame = toggle.button?.window?.frame else { return }
        // 每块屏幕都有自己的菜单栏，图标都靠右排，所以这一组离屏幕右边缘的距离在各块屏幕上一样。
        // 这一组左边的空余空间，最多到屏幕左边缘；有刘海的屏幕上，菜单栏图标只能排在刘海右边，最多到刘海右边缘。
        let screen = toggle.button?.window?.screen ?? NSScreen.main
        let distanceFromRight = (screen?.frame.maxX ?? 0) - (toggleFrame.minX - lastChain.span)
        let freeSpaces = NSScreen.screens.map { screen in
            let notchRight = screen.auxiliaryTopRightArea.map { $0.minX - screen.frame.minX } ?? 0
            return screen.frame.width - distanceFromRight - notchRight
        }
        let widths = Self.fillerWidths(
            freeSpaces: freeSpaces,
            narrowestScreen: NSScreen.screens.map(\.frame.width).min() ?? 0,
            count: lastChain.indices.count
        )
        var lengths = fillers.map { _ in CGFloat(0) }
        for (index, width) in zip(lastChain.indices, widths) { lengths[index] = width }
        isHidden = true
        apply(fillerLengths: lengths, symbol: "door.left.hand.closed", label: "显示隐藏的菜单栏图标")
    }

    /// 收起时每个补位项要多宽，第一个紧挨门（或紧挨插在门左边的图标）。
    ///
    /// macOS 26：最外侧的补位项设成 10000 宽，它左边的图标就被挤出屏幕。
    ///
    /// macOS 27（在 27.2 上实测）：
    /// - 宽度超过半个屏幕的状态栏项会被系统直接忽略，不起任何作用。
    /// - 放不下的图标会被系统从最左边开始收起来，几个状态栏项的宽度是加在一起算的。
    /// - 收起后留在门左边的补位项如果放不下，它自己也会被收进去，空位上就会出现系统的「«」。
    ///
    /// 所以补位项加起来不能小于空余空间最大的那块屏幕的空余空间（freeSpaces 是各屏幕空余空间的上限），
    /// 左边的图标就一定放不下，会被收起来。紧挨门的那一项只取「最小的空余空间 − 单项上限」，
    /// 它左边的项每个取一个上限。每块屏幕上，系统从左边收起外侧的补位项，
    /// 直到放得下为止，剩下的正好占住空位。只有一块屏幕时，就是外侧一项取上限、紧挨门的一项补差额。
    static func fillerWidths(freeSpaces: [CGFloat], narrowestScreen: CGFloat, count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        guard #available(macOS 27, *) else {
            return Array(repeating: 0, count: count - 1) + [10_000]
        }
        let cap = (narrowestScreen / 2 - 10).rounded(.down)
        guard count > 1 else { return [cap] }
        let inner = min(cap, max(0, (freeSpaces.min() ?? 0).rounded(.up) - cap))
        var needed = max(cap, (freeSpaces.max() ?? 0).rounded(.up) - inner)
        var widths = [inner]
        for _ in 1 ..< count {
            let width = min(cap, needed)
            widths.append(width)
            needed -= width
        }
        return widths
    }

    /// 补位项什么都不画，宽度怎么变都看不见；门的宽度从不改变，所以不会动。
    private func apply(fillerLengths: [CGFloat], symbol: String, label: String) {
        // 写入顺序决定系统怎么动画（逐帧录屏验证过）：
        // · 先写外侧、后写紧挨门的那个：图标原地淡入淡出，门旁边一直有宽补位项挡着，不会冒出「«」。
        // · 但展开时如果光标正停在某个补位项上（比如点了门左边的空白处），这个顺序会先闪出「«」，
        //   图标再从门边叠着弹出来；这时反过来，先写紧挨门的那个，图标就从左边平滑滑进来。
        var pairs = Array(zip(fillers, fillerLengths))
        let showing = fillerLengths.allSatisfy { $0 == 0 }
        let mouse = NSEvent.mouseLocation
        let hovered = fillers.contains { $0.button?.window?.frame.insetBy(dx: 0, dy: -2).contains(mouse) == true }
        if !(showing && hovered) { pairs.reverse() }
        for (filler, length) in pairs { filler.length = length }
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
            if doorView.image == nil {
                doorView.image = image
            } else {
                // 两张门图之间轻轻交叉淡化。SF Symbols 的替换动画对这两个符号会先缩小再放大，动作太大（逐帧看过）。
                doorView.wantsLayer = true
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.2
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                doorView.layer?.add(fade, forKey: "door")
                doorView.image = image
            }
        }
        toggle.button?.setAccessibilityLabel(label)
        toggle.button?.toolTip = "\(label)\n右键：设置"
    }

    private func scheduleAutoHide(minimumDelay: Int = 0) {
        guard autoHideDelay > 0 else { return }
        let delay = max(autoHideDelay, minimumDelay)
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            while let self, !Task.isCancelled {
                // 鼠标还在菜单栏上，或者有菜单开着，说明用户正在用，等会儿再收。
                // 门被拖到补位项左边时 hide() 会失败，也过一会儿再试。
                if !Self.isMenuBarInUse(), hide() { return }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private static func isMenuBarInUse() -> Bool {
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            // 刘海屏的菜单栏比 thickness 高；菜单栏设为自动隐藏时 visibleFrame 不扣菜单栏，所以取两者较大的。
            let menuBarHeight = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
            if mouse.y >= screen.frame.maxY - menuBarHeight { return true }
        }
        // 读窗口层级不需要屏幕录制权限。弹出菜单所在的层级就是 popUpMenu。
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { $0[kCGWindowLayer as String] as? Int == menuLevel }
    }

    // MARK: 提示气泡

    /// 在门下方弹出一段提示。
    private func showHint(_ text: String) {
        closeHint()
        guard let button = toggle.button, button.window != nil else { return }
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        label.isSelectable = false
        label.preferredMaxLayoutWidth = 300
        // 气泡不会按自动布局算尺寸，所以先算好文字大小，直接设定。
        let size = label.fittingSize
        label.frame = NSRect(x: 16, y: 14, width: size.width, height: size.height)
        let content = NSViewController()
        content.view = NSView(frame: NSRect(x: 0, y: 0, width: size.width + 32, height: size.height + 28))
        content.view.addSubview(label)

        let popover = NSPopover()
        popover.contentViewController = content
        popover.contentSize = content.view.frame.size
        popover.behavior = .applicationDefined
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // ThawLite 不在前台，transient 气泡不会因为点别处而关闭；抢前台又会打断用户。
        // 所以监听鼠标：在哪里按下都关掉（全局监听鼠标不需要辅助功能权限）。
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor in self?.closeHint() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.closeHint()
            return event
        }
        hint = (popover, [global, local].compactMap { $0 })
    }

    private func closeHint() {
        guard let hint else { return }
        hint.popover.close()
        hint.monitors.forEach(NSEvent.removeMonitor)
        self.hint = nil
    }

    // MARK: 点击与菜单

    @objc private func hiddenAreaClicked() {
        if isHidden { show() }
    }

    @objc private func toggleClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            // 和 Thaw 一样：临时挂上菜单再模拟点击，菜单由系统按菜单栏的标准位置和样式弹出，
            // 返回后摘掉，否则左键也会弹菜单。
            toggle.menu = makeMenu()
            toggle.button?.performClick(nil)
            toggle.menu = nil
        } else if isHidden {
            show()
        } else if !hide(userInitiated: true) {
            alert("门图标的位置不对", "门被拖到了隐藏区的左边。请按住 ⌘ 把门往右拖回去一点。")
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
        按住 ⌘ 拖动菜单栏图标，放到门左边的图标会被隐藏。
        左键点击门：显示或隐藏。收起时点门左边的空白处也能显示。
        右键点击门：设置。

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
