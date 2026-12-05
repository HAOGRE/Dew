import AppKit
import ServiceManagement

// Dew（侧幕）：把门图标左边的菜单栏图标藏起来，点一下门再显示。
//
// 原理：门左边紧挨着几个看不见的状态栏项（补位项）。收起时把它们撑宽，
// 它们左边的图标就没有位置了，系统会把这些图标收起来；宽度恢复成 0，图标就回来了。
// 门的宽度从不改变，所以切换时门不动也不闪，只有被隐藏的图标滑进滑出。
// 每个补位项要多宽见 fillerWidths。
//
// 图标间距：系统给每个状态栏项的窗口两边各加半个间距，长度为 0 的项也一样（间距 16 时就是 16 点宽）。
// 补位项展开时要是也占这么宽，门左边就会空出一段，被隐藏的图标挨不到门。这个设置每个 app 启动时各读各的
// （实测），所以 Dew 只把自己的间距设成 0：补位项真的变成 0 宽（留 1 点好区分位置），
// 门再把用户的间距加回自己的宽度里，看起来和别的图标间距一样。别的 app 不受影响。

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    // 同时新建的一组状态栏项，系统会按创建顺序从右往左紧挨着排（macOS 27.2 实测）。
    // 所以先建门，再建补位项，排出来就是 [补位项3][补位项2][补位项1][补位项0][门]。
    private let toggle = NSStatusBar.system.statusItem(withLength: NSStatusBar.system.thickness + Controller.doorPadding)
    /// 门图标画在这里而不是 button.image：这样开门关门时两张图能交叉淡化，而不是一下跳变。
    private let doorView = NSImageView()
    /// 看不见的补位项。macOS 27 上每项不能超过半个屏幕宽（见 fillerWidths），
    /// 4 项能覆盖最宽屏幕不超过最窄屏幕约两倍的多显示器组合。
    /// 4 项一直都在、一直挨着门：展开时每项只有 1 点宽（自己的图标间距是 0，见文件开头），这 4 点从门的左边距里扣掉。
    /// 以前按屏幕摘掉用不着的项、需要时再按原名字补回来，补回来的项会回到摘掉时的位置，
    /// 那时用户可能已经把图标拖到了那儿的右边，项就和门分开了，宽屏上藏不住（实测）。
    private var fillers = (0 ..< 4).map { _ in NSStatusBar.system.statusItem(withLength: Controller.restLength) }
    /// 补位项「收起来」时的长度。自己的间距是 0，长度 0 的项就是 0 宽，几项会报同一个位置，分不清谁挨着谁；留 1 点。
    nonisolated private static let restLength: CGFloat = 1
    /// 门的长度在图标之外再加多少：用户的图标间距，减去 4 个补位项占的 4 点（最多减掉左边那半个间距）。
    /// 这样展开时门两边离邻居都正好是一个图标间距。
    nonisolated static let doorInset = min(CGFloat(4) * restLength, userItemSpacing() / 2)
    nonisolated static let doorPadding = userItemSpacing() - doorInset

    /// 用户给所有 app 设的图标间距（Dew 自己的是 0，见文件开头）。没设过就是系统默认的 16。
    nonisolated static func userItemSpacing() -> CGFloat {
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            if let value = CFPreferencesCopyValue("NSStatusItemSpacing" as CFString, kCFPreferencesAnyApplication,
                                                  kCFPreferencesCurrentUser, host) as? Int {
                return CGFloat(value)
            }
        }
        return 16
    }
    private var layoutName = ""
    private let defaults = UserDefaults.standard
    private var isHidden = false
    private var autoHideTask: Task<Void, Never>?
    private var appsObservation: NSKeyValueObservation?
    private var hint: (popover: NSPopover, monitors: [Any], timeout: Task<Void, Never>)?
    /// 气泡是被哪一下按下关掉的：同一下落在门或抽屉上时只关气泡，不开关抽屉（不然想关提示，图标却跟着动了）。
    private var hintDismissedByPress: ContinuousClock.Instant?
    /// 上次收起时用到的补位项，以及它们左边缘到门左边缘的距离（展开时测的）。
    /// 门的位置在收起前后不变，有了这两个值，收起状态下也能直接重算宽度，不用先展开。
    private var lastChain: (indices: [Int], span: CGFloat, gap: CGFloat)?
    private var pendingLengths: DispatchWorkItem?
    private var dragMonitor: Any?
    private var dropMonitor: Any?
    private var flagMonitors: [Any] = []
    private var arranging = false
    /// 刚 ⌘ 拖过图标：下一次收起（不管是点门还是自动收起）要检查一遍摆得对不对，不对就提示。
    /// 只在点门时检查的话，开着「用完自动收起」（默认）就永远没有提示，图标没藏住也不知道为什么。
    private var needsArrangeCheck = false
    private var edgeTask: Task<Void, Never>?
    private var clickMonitor: Any?
    private var outsideClickTask: Task<Void, Never>?
    private var catcherTask: Task<Void, Never>?
    private var lastApply: ContinuousClock.Instant?
    private var doorMoveTask: Task<Void, Never>?
    /// 上次算补位项宽度时门的位置。
    private var collapsedDoorX: CGFloat?
    private var doorSwap: DispatchWorkItem?
    private var lastAreaClick: ContinuousClock.Instant?
    /// 紧挨门的补位项按算出来的宽度乘上这个比例。它被系统收起（门旁边冒出「«」）时减半，见 checkLeadFiller。
    private var innerScale: CGFloat = 1
    private var leadCheckTask: Task<Void, Never>?
    private var splitHintShownThisLaunch = false
    private var doorSymbol: String?
    private var moveMonitors: [Any] = []
    /// 光标在门所在屏幕的菜单栏这一条里，并且菜单栏确实显示着。只有这时才放透明窗口。
    private var barRevealed = false
    private var pointerInBand = false
    /// 光标进入菜单栏那一条的时刻。菜单栏可能藏着时（全屏 app），系统要光标停一会儿才把菜单栏放下来。
    private var bandEnteredAt: (screen: NSScreen, at: ContinuousClock.Instant)?
    /// 这一下 ⌘ 按下算不算整理图标：按下时判断一次（见 dragCouldBeArranging），拖动中不再重判。
    private var pressIsArranging = false
    private var lastDoorClick: ContinuousClock.Instant?
    /// 这么短时间内再点门，算作同一次点击。取系统的双击间隔，但不超过 0.4 秒，免得真想快速收回时没反应。
    private static var multiClickWindow: Duration { .milliseconds(Int(min(NSEvent.doubleClickInterval, 0.4) * 1000)) }
    private var screensTask: Task<Void, Never>?
    /// 看不见的「左边界」：新建的状态栏项会被系统放在所有图标的最左边（实测），
    /// 所以展开时它的位置就是被隐藏图标的左边缘。从它到门，就是「抽屉」的范围。
    private var edge: NSStatusItem?
    /// 收起时盖在空白上的透明窗口。按在状态栏项上，系统一定会画胶囊高亮；
    /// 按在这个窗口上，状态栏项根本收不到这次按下，也就不会亮。
    /// 收起后 0.7 秒内盖在被藏图标滑过的那一段上，见 coverSlidingIcons。
    private lazy var ghostCatcher = ClickCatcher { [weak self] isRight in
        if isRight { self?.showMenu() } else { self?.hiddenAreaClicked() }
    }
    private var ghostTask: Task<Void, Never>?
    private lazy var catcher = ClickCatcher { [weak self] isRight in
        if isRight { self?.hintDismissedByPress = nil; self?.showMenu() } else { self?.hiddenAreaClicked() }
    }
    /// 盖在门上的透明窗口。按下状态栏项，系统一定会在它周围画一段胶囊高亮，门也一样（逐帧看过：按住多久亮多久）。
    /// 让按下落在这个窗口上，门就不亮；门图标自己的开关淡化就是点击的反馈。按住 ⌘ 时让开，好拖动门。
    /// 它一直留在门上，只切换接不接点击，不反复加、撤窗口：在动画中加、撤窗口会让下一次展开变成原地淡入。
    private lazy var doorCatcher = ClickCatcher { [weak self] isRight in self?.doorPressed(isRight: isRight) }
    /// 展开时盖在门左边那几个补位项上：每项 1 点宽，4 项共 4 点，
    /// 按在上面系统照样画胶囊（实测）。这段空隙算门的一部分，按下就和点门一样。
    private lazy var gapCatcher = ClickCatcher { [weak self] isRight in self?.doorPressed(isRight: isRight) }

    /// 用完自动收起。旧版本存的是秒数（autoHideDelay），0 表示关闭，沿用这个选择。
    private var autoHide: Bool {
        get { defaults.object(forKey: "autoHide") as? Bool ?? (defaults.object(forKey: "autoHideDelay") as? Int != 0) }
        set { defaults.set(newValue, forKey: "autoHide") }
    }

    override init() {
        super.init()
        // 位置按这些名字保存。整组都是新名字时，系统才会把它们挨着排；
        // 只换一部分，沿用旧名字的项会回到原来的位置，和新项分开（实测）。
        // 所以改变项数时，要改 layout，让所有名字一起换新。
        // layoutGeneration 是「修复隐藏区」用的：整组换新名字重建，见 rebuildLayout。
        // 旧版本按系统间距排的位置，换成自己的间距 0 后各项宽度变了，系统会把它们按旧位置乱排（实测：补位项跑到
        // 别的图标左边，什么都藏不住，而且看不见、拖不回来）。所以升级时整组换新名字重建，排到最左边，再提示用户拖图标。
        // 方案 2：4 个补位项一直都在（以前摘掉的项补回来会落在别处，见 fillers）。用过方案 1 的也要重建一次。
        if defaults.integer(forKey: "itemSpacingScheme") != 2 {
            if defaults.object(forKey: "seenApps") != nil {
                defaults.set(defaults.integer(forKey: "layoutGeneration") + 1, forKey: "layoutGeneration")
                defaults.set(true, forKey: "justRebuilt")
                defaults.removeObject(forKey: "splitHintShown")
            }
            defaults.set(2, forKey: "itemSpacingScheme")
        }
        let generation = defaults.integer(forKey: "layoutGeneration")
        layoutName = generation == 0 ? "Dew.v1" : "Dew.v1.r\(generation)"
        toggle.autosaveName = "\(layoutName).Door"
        for (index, filler) in fillers.enumerated() {
            filler.autosaveName = "\(layoutName).Filler\(index)"
        }

        if let button = toggle.button {
            button.target = self
            button.action = #selector(toggleClicked)
            // 左键按下就响应，右键松开时弹菜单。
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
            doorView.imageScaling = .scaleNone
            doorView.translatesAutoresizingMaskIntoConstraints = false
            doorView.setAccessibilityElement(false)
            doorView.wantsLayer = true // 一开始就要有图层：第一次切换时才临时开，那一下的淡化可能不生效
            button.addSubview(doorView)
            NSLayoutConstraint.activate([
                // 左边距少了 doorInset，图标往左挪一半，右边距保持半个图标间距。
                doorView.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: -Self.doorInset / 2),
                doorView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            ])
        }
        // 收起时补位项撑满了门左边的空白。在上面按下鼠标，macOS 27 会画一整段胶囊高亮：
        // 这是系统画的，按钮透明、禁用、窗口透明都去不掉（实测）。
        // 所以让这片空白有意义：点它就展开被隐藏的图标，图标正好滑进这片位置。
        fillers.forEach(configure(filler:))

        // 第一次运行时，把正在运行的 app 都记为"见过"。
        let seenApps = defaults.stringArray(forKey: "seenApps")
        let isFirstRun = seenApps == nil
        // 同一个 app 常有好几个进程（比如 WebKit 的 GPU 进程），去掉重复的；旧版本存下的重复项也顺手清掉。
        let seen = Self.unique(seenApps ?? NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if seen != seenApps { defaults.set(seen, forKey: "seenApps") }
        // 只有菜单栏图标、没有程序坞图标的 app 启动时，系统不发 didLaunchApplication 通知，
        // 而它们恰恰是最常见的菜单栏 app。所以改为观察正在运行的 app 列表。
        appsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.new]) { [weak self] _, change in
            let ids = (change.newValue ?? []).filter(Self.mayShowMenuBarIcon).compactMap(\.bundleIdentifier)
            guard !ids.isEmpty else { return }
            Task { @MainActor in self?.appsLaunched(ids) }
        }
        // 屏幕变了（接显示器、改分辨率），宽度要按新屏幕重新算。
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        // 按住 ⌘ 在菜单栏上拖图标时先展开：整理图标时得看见隐藏区，才知道往哪儿放。
        // 松手后光标离开菜单栏，照常自动收起。全局鼠标监听不需要辅助功能权限。
        // 展开时点菜单栏上抽屉以外的地方（左边的空白、右边别的图标），就像点在弹出面板外面，立刻收起。
        // 点窗口或桌面不算：那可能是某个被隐藏图标弹出的面板，收起会把它的图标抽走；交给自动收起处理。
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            let command = event.modifierFlags.contains(.command)
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pressIsArranging = command && Self.isPointerInMenuBar() && self.dragCouldBeArranging()
                if command {
                    guard self.pressIsArranging else { return }
                    self.outsideClickTask?.cancel()
                    // 按住 ⌘ 是要拖图标整理：一按下就展开，开始拖之前隐藏区就已经在那儿了，落点不会在手底下移动。
                    // 展开着就别收：比如正要把右边的图标拖进抽屉，收起来目标位置就没了。
                    if self.isHidden, Self.isPointerInMenuBar() { self.show() }
                } else {
                    self.menuBarClicked()
                }
            }
        }
        makeEdge()
        // 换了桌面空间（比如切进全屏 app），菜单栏会不会自动隐藏要重新判断，透明窗口先撤掉。
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
                                                          name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        // 同一个桌面里 ⌘Tab 换到要求自动隐藏菜单栏的 app，也要重新判断；app 菜单长短变了，紧挨门那项缩过的也该恢复。
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated),
                                                          name: NSWorkspace.didActivateApplicationNotification, object: nil)
        // 睡醒、屏幕醒来：外接屏可能晚一会儿才回来，菜单栏重排过，按换屏处理一遍；光标状态也重新判断。
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke), name: name, object: nil)
        }
        // 收起时门右边的图标变多变少（别的 app 加了图标、在系统设置里关掉了几个），门会跟着左右移，
        // 门左边的空余空间就变了：变大会漏出被隐藏的图标，变小会挤出「«」。所以门一动就原地重算。
        if let window = toggle.button?.window {
            NotificationCenter.default.addObserver(self, selector: #selector(doorMoved), name: NSWindow.didMoveNotification, object: window)
        }
        fillers.forEach(observe(filler:))
        for monitor in [
            // 按着键拖出菜单栏时只有 dragged / up，没有 moved。
            NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]) { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerMoved() }
            },
            NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.pointerMoved() }
                return event
            },
        ] { if let monitor { moveMonitors.append(monitor) } }
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
            guard event.modifierFlags.contains(.command) else { return }
            MainActor.assumeIsolated {
                guard let self, Self.isPointerInMenuBar(), self.pressIsArranging else { return }
                self.arranging = true
                if self.isHidden { self.show() }
            }
        }
        // 按住 ⌘ 时三个透明窗口都让开：⌘ 拖门、⌘ 拖图标要按到真正的状态栏项上。
        for monitor in [NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] _ in
            MainActor.assumeIsolated { self?.modifiersChanged() }
        }, NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.modifiersChanged()
            return event
        }] { if let monitor { flagMonitors.append(monitor) } }
        // 整理完（⌘ 拖完松手），图标可能被拖到了左边界的左边：重建左边界，让它还是在所有图标的最左边，
        // 否则点那个图标会被当成「点在抽屉外面」而收起。
        dropMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.arranging else { return }
                self.arranging = false
                self.needsArrangeCheck = true
                self.edgeTask?.cancel()
                self.edgeTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(600)) // 等系统把图标放好
                    self?.makeEdge()
                }
            }
        }

        show()
        hideWhenSettled()
        // 第一次运行或刚修复过，整组是新建的，会排在所有图标的左边，什么都还没隐藏，告诉用户下一步做什么。
        let justRebuilt = defaults.bool(forKey: "justRebuilt")
        if isFirstRun || justRebuilt {
            defaults.removeObject(forKey: "justRebuilt")
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5)) // 等门在菜单栏上排好
                self?.showHint(justRebuilt ? L("""
                隐藏区已经重建好了。
                按住 ⌘，把要藏的图标重新拖到门的左边。
                """, """
                The hidden area has been rebuilt.
                Hold ⌘ and drag the icons you want hidden back to the left of the door.
                """) : L("""
                按住 ⌘，把不常用的菜单栏图标拖到门的左边，
                它们就会被藏起来。

                点门：显示或隐藏　右键点门：设置
                """, """
                Hold ⌘ and drag the menu bar icons you rarely use
                to the left of the door to hide them.

                Click the door: show or hide　Right-click: settings
                """))
            }
        }
    }

    // MARK: 边界情况

    private static let fillerNotifications: [Notification.Name] = [
        NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeOcclusionStateNotification,
    ]

    private func configure(filler: NSStatusItem) {
        guard let button = filler.button else { return }
        button.target = self
        button.action = #selector(hiddenAreaClicked)
        // 和门一样按下就响应：图标马上开始滑进来。
        button.sendAction(on: .leftMouseDown)
        (button.cell as? NSButtonCell)?.highlightsBy = []
        button.alphaValue = 0
        button.setAccessibilityElement(false)
    }

    private func observe(filler: NSStatusItem) {
        guard let window = filler.button?.window else { return }
        for name in Self.fillerNotifications {
            NotificationCenter.default.addObserver(self, selector: #selector(fillerMoved), name: name, object: window)
        }
    }

    @objc private func fillerMoved() {
        alignCatcher()
        checkLeadFiller()
    }

    /// 紧挨门的补位项被系统收起了，门旁边就是系统的「«」。这通常是因为前台 app 的菜单太长，或者刘海旁边太挤，
    /// 事先量不到。所以收起后看一眼：它没摆出来，就把它缩小一半再算，直到摆得下（外侧的项照样把图标挤走）。
    /// 只在补位项不止一个时这样做：只剩一个时缩小了，左边的图标就可能露出来。
    private func checkLeadFiller() {
        guard isHidden, let lastChain, lastChain.indices.count > 1, let lead = lastChain.indices.first,
              fillers[lead].length > 8, leadCheckTask == nil
        else { return }
        // 已经在等就不重新计时：门右边的读数每秒都在变，每次都重来，这个检查就永远轮不到。
        leadCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700)) // 等这一轮重排和动画结束
            guard let self, !Task.isCancelled else { return }
            // 这期间原地重算过（比如门挪了），等那一轮动画也放完再看，别直接放弃：之后可能再没有通知来触发检查。
            while let lastApply, ContinuousClock.now - lastApply < .milliseconds(600) {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, isHidden else { leadCheckTask = nil; return }
            }
            leadCheckTask = nil
            guard isHidden, self.lastChain?.indices.first == lead,
                  let window = fillers[lead].button?.window, !window.occlusionState.contains(.visible),
                  innerScale > 1.0 / 64
            else { return }
            innerScale /= 2
            _ = recollapse()
        }
    }

    @objc private func spaceChanged() {
        barRevealed = false
        pointerInBand = false
        bandEnteredAt = nil // 切到全屏空间时光标可能本来就在顶上，菜单栏要重新等它放下来
        alignCatcher()
        pointerMoved() // 光标没动也重新判断一次
    }

    @objc private func woke() {
        spaceChanged()
        screensChanged()
    }

    @objc private func appActivated() {
        spaceChanged()
        if innerScale < 1 {
            innerScale = 1
            if isHidden { _ = recollapse() }
        }
    }

    @objc private func doorMoved() {
        // 门挪了几点也要跟着对准：抽屉那块的右边缘、空隙那块都以门为准，不对准会压住门或者露出一条缝。
        alignCatcher()
        // 门右边的图标宽度常常一跳一跳地变（网速、CPU 这类读数，每秒都在变），门跟着挪几点。
        // 挪几点不用管：空出来的几点放不下一个图标，多占的几点只会让最外侧的补位项被系统收起，图标照样藏着。
        // 挪得多了才重算，不然每秒都要重排一次菜单栏。
        guard isHidden, let door = toggle.button?.window?.frame, let collapsedDoorX,
              abs(door.minX - collapsedDoorX) >= 16
        else { return }
        doorMoveTask?.cancel()
        doorMoveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150)) // 一次重排里门会连着动几下，等它停下
            guard let self, !Task.isCancelled, isHidden else { return }
            _ = recollapse()
        }
    }

    /// 透明窗口只在「菜单栏一定显示着、光标就在上面」时才放。否则菜单栏自动隐藏、或者全屏 app 里，
    /// 它会留在屏幕顶上，挡住浏览器标签之类的点击（实测：菜单栏缩上去后补位项的窗口位置不变，没有任何通知）。
    /// 菜单栏可能藏着时（见 menuBarMayBeHidden）就不放：光标碰一下顶边不代表菜单栏已经出来了，
    /// 这时宁可让空白处按下时闪一下系统的高亮，也不能吞掉别的 app 的点击。点过门例外：点得到门，菜单栏一定显示着。
    private func pointerMoved() {
        // 光标进入顶上那一条的时刻，按光标所在的屏幕算：全屏 app 里菜单栏藏着时，门的窗口不在任何屏幕上。
        let mouse = NSEvent.mouseLocation
        if let pointerScreen = NSScreen.screens.first(where: { Self.isPoint(mouse, on: $0) }),
           mouse.y >= pointerScreen.frame.maxY - Self.menuBarHeight(on: pointerScreen) {
            if bandEnteredAt?.screen != pointerScreen { bandEnteredAt = (pointerScreen, .now) }
        } else {
            bandEnteredAt = nil
        }
        guard let screen = toggle.button?.window?.screen else {
            barRevealed = false
            pointerInBand = false
            return alignCatcher()
        }
        let inBand = Self.isPoint(mouse, on: screen) && mouse.y >= screen.frame.maxY - Self.menuBarHeight(on: screen)
        let wasRevealed = barRevealed
        if !inBand {
            barRevealed = false
            pointerInBand = false
        } else if !pointerInBand {
            // 只在光标进入这一条时查一次（要列一遍所有窗口），在条里移动不再查。
            pointerInBand = true
            barRevealed = !Self.menuBarMayBeHidden(on: screen)
        }
        if barRevealed != wasRevealed { alignCatcher() }
    }

    /// ⌘ 拖动是不是在整理菜单栏图标。菜单栏一定显示着时，在那一条里拖就是。可能藏着时（全屏 app 里内容一直铺到顶），
    /// 在顶上 ⌘ 拖可能只是在 app 里选字、拖标签：要光标在那一条里停够菜单栏放下来的时间，而且是从状态栏图标那一段开始拖。
    private func dragCouldBeArranging() -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { Self.isPoint(mouse, on: $0) }) else { return false }
        if !Self.menuBarMayBeHidden(on: screen) { return true }
        guard let entered = bandEnteredAt, entered.screen == screen, ContinuousClock.now - entered.at >= .milliseconds(700)
        else { return false }
        // 状态栏图标那一段：左边界项在这块屏幕上就以它为准；不在（菜单栏还没放下来，位置不可信）就只认屏幕右半边。
        let edgeX = edge?.button?.window.flatMap { $0.screen == screen ? $0.frame.minX : nil }
        return mouse.x >= (edgeX.map { $0 - 40 } ?? screen.frame.midX)
    }

    /// 不用任何权限能看到的三种情况（实测）：系统设置里开了自动隐藏菜单栏；前台 app 自己要求自动隐藏
    /// （比如 iTerm 的选项，系统的 presentationOptions 里能读到）；全屏 app（它的窗口盖住了菜单栏那一条）。
    private static func menuBarMayBeHidden(on screen: NSScreen) -> Bool {
        if UserDefaults.standard.bool(forKey: "_HIHideMenuBar") { return true }
        // .fullScreen 是前台 app 的，多显示器时别的屏幕上菜单栏照常显示；全屏按下面「窗口盖住菜单栏」逐屏判断。
        if !NSApp.currentSystemPresentationOptions.isDisjoint(with: [.autoHideMenuBar, .hideMenuBar]) { return true }
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let top = mainHeight - screen.frame.maxY
        let band = CGRect(x: screen.frame.minX, y: top, width: screen.frame.width, height: menuBarHeight(on: screen) - 1)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let dict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict), bounds.width > 1, bounds.height > 1
            else { return false }
            // 上方屏幕的窗口垂下来一点也会碰到这一条，那不是全屏：全屏窗口是从这块屏幕的顶边开始的。
            return bounds.minY >= top - 1 && bounds.intersects(band)
        }
    }

    /// 每次都用新名字新建，系统才会把它放到最左边；沿用旧名字会回到上次的位置，
    /// 那时如果有别的 app 新加了图标，它们就跑到左边界外面去了。
    private func makeEdge() {
        if let edge { NSStatusBar.system.removeStatusItem(edge) }
        let generation = defaults.integer(forKey: "edgeGeneration") + 1
        defaults.set(generation, forKey: "edgeGeneration")
        let item = NSStatusBar.system.statusItem(withLength: Self.restLength)
        item.autosaveName = "Dew.Edge\(generation)"
        if let button = item.button {
            button.isEnabled = false
            button.alphaValue = 0
            button.setAccessibilityElement(false)
        }
        edge = item
    }

    /// 展开状态下，抽屉在屏幕上的范围：从左边界到门的右边缘。拿不到时返回 nil。
    /// 左边界被系统收起时（隐藏的图标太多，展开后菜单栏放不下），抽屉就一直伸到状态栏区域的最左边：
    /// 有刘海是刘海右边缘，没有就是屏幕左边缘。
    private var drawerFrame: NSRect? {
        guard let doorFrame = toggle.button?.window?.frame, doorFrame.width > 0,
              let screen = toggle.button?.window?.screen
        else { return nil }
        var left = screen.auxiliaryTopRightArea?.minX ?? screen.frame.minX
        if let edgeFrame = edge?.button?.window?.frame, edgeFrame.width > 0,
           abs(edgeFrame.maxY - doorFrame.maxY) <= 1, edgeFrame.minX < doorFrame.minX {
            left = edgeFrame.minX
        }
        return NSRect(x: left, y: doorFrame.minY, width: doorFrame.maxX - left, height: doorFrame.height)
    }

    /// 展开时点在抽屉外面的空处，就收起，像点在弹出面板外面一样。
    /// 但点的如果是会弹出菜单或面板的东西（app 菜单、别的图标、左边界没框住的新图标），说明用户正在用菜单栏：
    /// 这时收起会让动画和菜单同时出现，甚至把正弹出菜单的图标抽走。所以等一下，没有弹出东西才收起；
    /// 弹出了就交给自动收起，用完再收。
    private func menuBarClicked() {
        if let lastAreaClick, ContinuousClock.now - lastAreaClick < Self.multiClickWindow { return }
        guard !isHidden, Self.isPointerInMenuBar(), let drawer = drawerFrame,
              let screen = toggle.button?.window?.screen
        else { return }
        let mouse = NSEvent.mouseLocation
        // 每块屏幕都有自己的菜单栏，图标离右边缘的距离一样，所以别的屏幕上抽屉在同样的相对位置（刘海屏上最多到刘海右边）。
        var drawerOnScreen = drawer
        if !Self.isPoint(mouse, on: screen),
           let pointerScreen = NSScreen.screens.first(where: { Self.isPoint(mouse, on: $0) }) {
            let right = pointerScreen.frame.maxX - (screen.frame.maxX - drawer.maxX)
            let leftLimit = pointerScreen.auxiliaryTopRightArea?.minX ?? pointerScreen.frame.minX
            let left = max(leftLimit, right - drawer.width)
            drawerOnScreen = NSRect(x: left, y: drawer.minY, width: max(0, right - left), height: drawer.height)
        }
        if (drawerOnScreen.minX ... drawerOnScreen.maxX).contains(mouse.x) {
            outsideClickTask?.cancel() // 点外面后马上又点回抽屉里：那次「点外面」作废
            return
        }
        outsideClickTask?.cancel()
        outsideClickTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, !Task.isCancelled, !isHidden, !Self.isMenuOrPanelOpen() else { return }
            hide()
        }
    }

    /// 只看可能有菜单栏图标的 app。XPC 服务（存储面板、WebKit）、框架里的辅助进程（浏览器和 Electron 的渲染进程）
    /// 也会出现在运行列表里，不过滤的话，第一次打开存储面板就会展开 20 秒，莫名其妙。
    /// 嵌在别的 app 里的登录项要留着：天气、iStat Menus 的菜单栏图标就是这种（实测）。
    nonisolated private static func mayShowMenuBarIcon(_ app: NSRunningApplication) -> Bool {
        guard app.activationPolicy != .prohibited, let path = app.bundleURL?.path else { return false }
        return !path.hasSuffix(".xpc") && !path.contains(".xpc/") && !path.contains(".framework/")
    }

    /// 去掉重复的，保留第一次出现的顺序。
    static func unique(_ ids: [String]) -> [String] {
        var set = Set<String>()
        return ids.filter { set.insert($0).inserted }
    }

    /// macOS 会把新出现的菜单栏图标放在最左边，也就是隐藏区里。
    /// 不用权限就没法知道"出现了新图标"，所以退一步：
    /// 第一次见到某个 app 启动时展开一次，让它的新图标露出来。
    private func appsLaunched(_ ids: [String]) {
        guard var seen = defaults.stringArray(forKey: "seenApps") else { return }
        let new = Self.unique(ids).filter { !seen.contains($0) }
        guard !new.isEmpty else { return }
        seen.append(contentsOf: new)
        defaults.set(seen, forKey: "seenApps")
        // 新 app 的图标会出现在最左边，重建左边界，让它仍然在所有图标的最左边。
        // 有些 app 过几秒才创建图标，所以 10 秒后再建一次。
        makeEdge()
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.makeEdge() }
        // 有些 app 启动后过几秒才创建图标，所以至少展开 20 秒。
        // 展开着也要重新计时：不然它可能下一秒就收起，图标还没建好就进了隐藏区，而这个 app 已经记成「见过」了。
        // 关了自动收起、又是用户自己打开的抽屉，就别管它：不然 20 秒后会把用户特意开着的抽屉收掉。
        if isHidden || autoHide { show(minimumDelay: 20) }
    }

    /// 屏幕变了，宽度要按新屏幕重新算。收起状态下原地重算，不先展开，被隐藏的图标就不会闪出来。
    /// 系统排好菜单栏要一点时间，所以稍后再算一次。
    @objc private func screensChanged() {
        // 接拔显示器时这个通知会连着来好几次，只按最后一次算，否则几个任务会轮流展开、收起。
        screensTask?.cancel()
        doorMoveTask?.cancel()
        leadCheckTask?.cancel()
        leadCheckTask = nil
        innerScale = 1
        guard isHidden else { return }
        screensTask = Task { [weak self] in
            let delays = [200, 800, 1500] // 外接屏睡醒、握手慢时要晚一些才回来
            for (attempt, delay) in delays.enumerated() {
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, !Task.isCancelled, isHidden else { return }
                if !recollapse() {
                    // 算不了都是因为屏幕还没回来（门没有窗口、没有屏幕）。补位项还是原来的宽度，图标照样藏着，
                    // 先别展开，等下一次；最后一次还不行，才展开重新找。
                    if attempt < delays.count - 1 { continue }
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
            var previous: [NSRect] = []
            for attempt in 0... {
                try? await Task.sleep(for: .milliseconds(attempt < 50 ? 100 : 2000))
                guard let self, !Task.isCancelled else { return }
                if isHidden { return }
                // 连着两次读到的位置一样，才算排好了。
                let layout = ([toggle] + fillers).map { $0.button?.window?.frame ?? .zero }
                defer { previous = layout }
                guard layout == previous else { continue }
                // 还没建好窗口的项报 .zero，两次都是 .zero 也算「一样」。前 3 秒等全部项都有了位置，
                // 否则只认出一项就收，会把它当成整串记下来（之后一直只用一项，app 菜单一长就冒「«」）。
                if attempt < 30, layout.contains(where: { $0.width <= 0 }) { continue }
                // 用户正在用菜单栏（光标在上面、按着键、开着菜单或面板）就先不收，免得从手底下抽走。
                if !Self.isMenuBarInUse(), hide() { return }
            }
        }
    }

    /// 兜底：门被刘海或其他图标挤没时，在访达里再打开一次侧幕就会全部展开。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show(waitForVisit: true)
        return false
    }

    // MARK: 显示与隐藏

    /// waitForVisit：等光标来过菜单栏、再离开，才开始算自动收起。用户不在菜单栏时替他展开的（比如从访达再打开一次），
    /// 他还得把光标移过去才看得到，不能刚移到半路就收了。
    private func show(minimumDelay: Int = 0, waitForVisit: Bool = false) {
        // 收起前安排的事都作废：过一会儿才判断的「点在外面」、换屏后的重算、对准透明窗口。
        autoHideTask?.cancel()
        outsideClickTask?.cancel()
        screensTask?.cancel()
        doorMoveTask?.cancel()
        catcherTask?.cancel()
        leadCheckTask?.cancel()
        leadCheckTask = nil
        catcher.park()
        ghostTask?.cancel()
        ghostCatcher.park()
        isHidden = false
        apply(fillerLengths: fillers.map { _ in Self.restLength }, symbol: "door.left.hand.open", label: L("隐藏菜单栏图标", "Hide menu bar icons"))
        alignCatcher()
        placeCatcher()
        scheduleAutoHide(minimumDelay: minimumDelay, waitForVisit: waitForVisit)
    }

    /// 返回 false 表示门左边没有补位项（门被拖到了它们左边），没有隐藏。
    @discardableResult
    private func hide(userInitiated: Bool = false) -> Bool {
        // 没隐藏成功时不能取消自动收起，否则就再也不会自动收起了。
        guard let toggleFrame = toggle.button?.window?.frame else { return false }

        // 刚展开不到半秒就又收起（放在最前面：缩回途中位置乱，下面的检查会误判成「门被拖到了左边」）：补位项还在往回缩，位置还在变，这时认出来的那串可能不全。
        // 门和补位项这期间没动过，就沿用上次认出的那串。
        if fillersShrinking, lastChain != nil {
            guard collapse() else { return false }
            autoHideTask?.cancel()
            outsideClickTask?.cancel()
            screensTask?.cancel()
            doorMoveTask?.cancel()
            return true
        }

        // 从门往左找最近的补位项，再从它往左找一个挨一个的补位项。状态栏项的窗口是一个挨一个铺开的，
        // 紧挨着的两项，左边那项的右边缘正好是右边那项的左边缘（图标间距 4、10、16 下都实测过）；
        // 中间夹着别的图标，就会隔开至少一个图标的宽度。不能按固定的几 pt 判断：间距设置不同，项的宽度也不同。
        // app 菜单太长（或刘海屏右边太窄）时，系统从左往右把放不下的项收进「«」：先是被藏的图标，再是外侧的补位项。
        // 被收起的项窗口还在菜单栏那一条上，但 occlusionState 没有 .visible，位置也乱了（挪到别处、几项叠在同一处，实测）。
        // 它们不是被用户拆散的，只是暂时摆不下：不参与找链，最后接在链的外侧。
        let squeezed = fillers.indices.filter { index in
            guard let window = fillers[index].button?.window else { return false }
            return toggle.button?.window?.occlusionState.contains(.visible) == true
                && !window.occlusionState.contains(.visible)
        }
        let leftOfDoor = fillers.indices
            .filter { !squeezed.contains($0) }
            .compactMap { index in fillers[index].button?.window.map { (index: index, frame: $0.frame) } }
            // 被系统收起的项，窗口不在菜单栏上。
            .filter { $0.frame.minX < toggleFrame.minX && abs($0.frame.maxY - toggleFrame.maxY) <= 1 }
            .sorted { $0.frame.minX > $1.frame.minX }
        guard let nearest = leftOfDoor.first else { return false }
        var chain = [nearest]
        for entry in leftOfDoor.dropFirst() {
            guard let last = chain.last, abs(last.frame.minX - entry.frame.maxX) <= 2 else { break }
            chain.append(entry)
        }
        // 刚创建、还没排进菜单栏的项，窗口宽度是 0，或者几项报的是同一个位置（实测启动时出现过），这时位置不可信。
        // 只认出一项就收，会把全部宽度压在一项上，旁边 app 菜单一长就放不下，门旁边冒出「«」（实测）。
        let xs = leftOfDoor.map(\.frame.minX)
        guard toggleFrame.width > 0, chain.allSatisfy({ $0.frame.width > 0 }), Set(xs).count == xs.count else { return false }
        let previousChain = lastChain
        // 只有链一直连到最外侧时，被收起的才是它的延续（它们只会是最外侧的几项）；链在中途断了就是真的拆散了。
        let chainReachesEnd = chain.count == leftOfDoor.count
        let indices = chain.map(\.index) + (chainReachesEnd ? squeezed : [])
        lastChain = (indices, toggleFrame.minX - (chain.last?.frame.minX ?? toggleFrame.minX),
                     max(0, toggleFrame.minX - nearest.frame.maxX))
        guard collapse() else {
            lastChain = previousChain
            return false
        }
        autoHideTask?.cancel()
        outsideClickTask?.cancel()
        screensTask?.cancel()
        doorMoveTask?.cancel()

        // ⌘ 拖图标时在门的左半边松手，系统会把它插在补位项和门之间（实测）。
        // 它左边的图标照样会藏起来，它自己留在门旁边。没法替用户挪动别的 app 的图标，只能告诉用户。
        let diagnose = userInitiated || needsArrangeCheck
        needsArrangeCheck = false
        if diagnose, toggleFrame.minX - nearest.frame.maxX > 2 {
            showHint(L("门左边紧挨着的图标没有藏起来。\n按住 ⌘ 把它往左再拖过一个图标的距离就好。",
                       "The icon right next to the door isn’t hidden.\nHold ⌘ and drag it about one icon further left."))
        } else if diagnose, indices.count < fillers.count,
                  chain.count == 1 ? !splitHintShownThisLaunch : !defaults.bool(forKey: "splitHintShown") {
            // 有图标被拖进了补位项中间，或者门被拖过了几个补位项：能用的补位项少了，
            // app 菜单一长、或者接上宽屏，就可能藏不全、冒出「«」；只剩一个时基本一定会（实测）。
            // 看不见的项没法拖回去，只能整组重建。只剩一个时每次启动提醒一次，否则只提醒一次。
            defaults.set(true, forKey: "splitHintShown")
            splitHintShownThisLaunch = true
            showHint(L("隐藏区的边界被拆散了，有时可能藏不全。\n右键点门，选「修复隐藏区…」可以重建。",
                       "The edge of the hidden area got split up, so some icons may not hide.\nRight-click the door and choose “Repair Hidden Area…” to rebuild it."))
        }
        return true
    }

    /// 收起状态下按当前屏幕重算宽度。返回 false 表示没法原地重算（比如门不见了）。
    private func recollapse() -> Bool {
        guard lastChain != nil, let frame = toggle.button?.window?.frame, frame.width > 0 else { return false }
        return collapse()
    }

    /// 按 lastChain 和门现在的位置，算出各补位项的宽度并收起。
    @discardableResult
    private func collapse() -> Bool {
        // 门所在的屏幕要按门的位置找。拿不到（刚拔显示器、睡眠中屏幕列表是空的）就不算，等下次再算；
        // 不能拿 NSScreen.main 顶替：那是当前窗口所在的屏幕，可能是另一块，算出来的宽度会错。
        guard let lastChain, let toggleFrame = toggle.button?.window?.frame,
              let screen = toggle.button?.window?.screen ?? NSScreen.screens.first(where: { $0.frame.intersects(toggleFrame) })
        else { return false }
        // 每块屏幕都有自己的菜单栏，图标都靠右排，所以这一组离屏幕右边缘的距离在各块屏幕上一样。
        // 这一组左边的空余空间，最多到屏幕左边缘；有刘海的屏幕上，菜单栏图标只能排在刘海右边，最多到刘海右边缘。
        collapsedDoorX = toggleFrame.minX
        let distanceFromRight = screen.frame.maxX - (toggleFrame.minX - lastChain.span)
        let freeSpaces = NSScreen.screens.map { screen in
            let notchRight = screen.auxiliaryTopRightArea.map { $0.minX - screen.frame.minX } ?? 0
            return screen.frame.width - distanceFromRight - notchRight
        }
        // 连门都摆不下的屏幕（窄竖屏上门被挤进「«」）不算：那块屏幕上什么都看不见，按它算会把紧挨门的一项算成 0。
        let usable = zip(NSScreen.screens, freeSpaces).filter { $0.1 > 0 }
        let tightest = usable.min { $0.1 < $1.1 }?.0
        let widths = Self.fillerWidths(
            freeSpaces: usable.isEmpty ? [0] : usable.map(\.1),
            narrowestScreen: NSScreen.screens.map(\.frame.width).min() ?? 0,
            count: lastChain.indices.count,
            tightestHasNotch: tightest?.auxiliaryTopRightArea != nil,
            itemPadding: itemPadding()
        )
        var lengths = fillers.map { _ in Self.restLength }
        for (index, width) in zip(lastChain.indices, widths) { lengths[index] = max(Self.restLength, width) }
        if lastChain.indices.count > 1, let lead = lastChain.indices.first, innerScale < 1 {
            // 在门所在的屏幕上外侧的项本来就放不下、被系统收起了，少这点宽度不影响；但更宽的屏幕上它们都摆得下，
            // 总宽度少了图标就会漏出来。所以让出来的宽度转给外侧的项，每项仍不超过半个屏幕的上限（超过会被系统忽略）。
            let scaled = (lengths[lead] * innerScale).rounded(.down)
            var freed = lengths[lead] - scaled
            lengths[lead] = scaled
            let cap = Self.fillerCap(narrowestScreen: NSScreen.screens.map(\.frame.width).min() ?? 0, itemPadding: itemPadding())
            for index in lastChain.indices.dropFirst() where freed > 0 {
                let added = min(freed, max(0, cap - lengths[index]))
                lengths[index] += added
                freed -= added
            }
        }
        if !isHidden { coverSlidingIcons(lengths: lengths, lead: lastChain.indices.first) }
        isHidden = true
        apply(fillerLengths: lengths, symbol: "door.left.hand.closed", label: L("显示隐藏的菜单栏图标", "Show hidden menu bar icons"))
        alignCatcher() // 空隙那块马上让开（补位项要撑开了）；抽屉那块等动画放完，placeCatcher 再对准
        pointerMoved()
        placeCatcher()
        return true
    }

    /// 收起时被藏的图标先往左滑一段、停在那儿淡出，约 0.25～0.65 秒才真正消失；这期间它们的窗口还在，
    /// 按下去会打开那个图标的面板，面板悬在半路、指着一片空白（用户截图）。抽屉那块透明窗口这时还不能接点击（见 alignAreaCatcher），
    /// 而且它只盖补位项，盖不到图标停下的地方。所以另用一块，盖住图标滑过和停下的那一段：从被藏图标的左边界往左挪紧挨门那项的宽度，到门为止。
    /// 那一段刚才还摆着图标，不会有 app 菜单。0.7 秒后让开。按在上面就和按空白处一样：重新展开。
    private func coverSlidingIcons(lengths: [CGFloat], lead: Int?) {
        ghostTask?.cancel()
        guard barRevealed, let lead, let door = toggle.button?.window?.frame,
              let edgeWindow = edge?.button?.window, edgeWindow.occlusionState.contains(.visible),
              abs(edgeWindow.frame.maxY - door.maxY) <= 1, edgeWindow.frame.maxX < door.minX
        else { return }
        let screenLeft = toggle.button?.window?.screen?.frame.minX ?? 0
        let left = max(screenLeft, edgeWindow.frame.maxX - lengths[lead])
        guard door.minX - left > 1 else { return }
        ghostCatcher.cover(NSRect(x: left, y: door.minY, width: door.minX - left, height: door.height), above: toggle.button?.window)
        ghostTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.ghostCatcher.park()
        }
    }

    /// 刚展开、补位项还在往回缩：窗口位置和宽度都不可信。动画约 0.5 秒，和别处一样按 0.6 秒算；
    /// 缩到最后几点宽时只看宽度认不出来（补位项本身只有 1 点），所以主要看时间，宽度只是兜底。
    private var fillersShrinking: Bool {
        if !isHidden, let lastApply, ContinuousClock.now - lastApply < .milliseconds(600) { return true }
        return fillers.contains { ($0.button?.window?.frame.width ?? 0) > 40 }
    }

    /// 系统给每个状态栏项额外加的宽度：窗口宽度 = length + 它（就是图标间距，4、10、16，实测）。
    /// 直接量补位项的窗口：宽度一直是准的（原点才会过时），而且跟着这个进程实际用的间距走，
    /// 不管它来自系统设置、启动参数还是以后的系统默认值。量不到（窗口还没建好）就按系统默认的 16 算，宁宽勿窄。
    private func itemPadding() -> CGFloat {
        let measured = fillers.compactMap { item in item.button?.window.map { $0.frame.width - item.length } }
            .filter { $0 >= 0 && $0 <= 40 }
        return measured.max() ?? 16
    }

    /// 补位项排好要等动画走完，所以分几次对准；菜单栏自动隐藏、换屏时位置也会变，跟着补位项的窗口走。
    private func placeCatcher() {
        catcherTask?.cancel()
        catcherTask = Task { [weak self] in
            for delay in [650, 400, 700] { // 动画放完（约 0.6 秒）后对准，之后再校正两次
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, !Task.isCancelled else { return }
                alignCatcher()
            }
        }
    }

    private func modifiersChanged() {
        gapCatcher.modifiersChanged()
        catcher.modifiersChanged()
        doorCatcher.modifiersChanged()
    }

    private func alignCatcher() {
        alignDoorCatcher()
        alignAreaCatcher()
        alignGapCatcher()
    }

    /// 展开时门左边连着的那串补位项（各 1 点宽，窗口位置这时是准的）。门和它们之间夹着别人的图标时，只盖补位项。
    private func alignGapCatcher() {
        guard !isHidden, barRevealed, let door = toggle.button?.window, door.occlusionState.contains(.visible)
        else { return gapCatcher.park() }
        // 展开动画放完之前补位项还在缩，位置不准，先不动（已经放好的位置一般没变，照样能接）。
        if let lastApply, ContinuousClock.now - lastApply < .milliseconds(600) {
            // 门和补位项之间夹着图标时（lastChain.gap）旧位置盖的是那个图标，不能接。
            let stillFlush = gapCatcher.isVisible && abs(gapCatcher.frame.maxX - door.frame.minX) <= 2
                && (lastChain?.gap ?? 0) <= 2
                && abs(gapCatcher.frame.maxY - door.frame.maxY) <= 1
            return stillFlush ? gapCatcher.resume() : gapCatcher.park()
        }
        var chain: NSRect?
        let frames = fillers.compactMap { item in item.length <= Self.restLength ? item.button?.window?.frame : nil }
            .filter { abs($0.maxY - door.frame.maxY) <= 1 && $0.maxX <= door.frame.minX + 2 && $0.width <= 40 }
            .sorted { $0.minX > $1.minX }
        for frame in frames {
            if let current = chain {
                guard abs(current.minX - frame.maxX) <= 2 else { break }
                chain = current.union(frame)
            } else {
                chain = frame
            }
        }
        guard let chain, chain.width >= Self.restLength else { return gapCatcher.park() }
        gapCatcher.cover(chain, above: door)
    }

    /// 门被系统收起（app 菜单太长）时它的窗口不在 .visible 里，这时让开，不然会挡住 app 菜单。
    private func alignDoorCatcher() {
        guard barRevealed, let window = toggle.button?.window, window.screen != nil,
              window.occlusionState.contains(.visible)
        else { return doorCatcher.park() }
        doorCatcher.toolTip = toggle.button?.toolTip
        doorCatcher.cover(window.frame, above: window)
    }

    private func alignAreaCatcher() {
        guard isHidden, barRevealed, let lastChain, let door = toggle.button?.window?.frame else { return catcher.park() }
        // 收起动画放完之前不接点击：动画中途让透明窗口开始接点击，下一次展开会变成原地淡入
        // （交替对照：动画中就接 10/77 次淡入，放完再接 1/66）。代价是收起后 0.6 秒内按空白处仍会闪一下胶囊。
        // placeCatcher 会在动画放完后再来对准。这期间也不能留在旧位置接点击（原地重算时宽度变了，旧位置可能盖着 app 菜单），
        // 所以先不接点击；不接点击不会打乱动画，展开时也是这样。
        if let lastApply, ContinuousClock.now - lastApply < .milliseconds(600) { return catcher.park() }
        // 只盖住这一串补位项（它们一个挨一个，中间不会夹着别的图标），从门（或门左边紧挨着的东西）往左铺。
        // 不能直接用各项窗口的 frame：撑宽的项窗口原点不会跟着往左挪，只有宽度对（实测 x=958、宽 954，伸到了门右边）。
        // 放不下被系统收起的外侧项会被铺到屏幕左边外面，裁掉就行。
        // 只算系统真正摆出来的项：放不下被收起的项（app 菜单太长时外侧那项就是），窗口的 occlusionState 里没有 .visible，
        // 宽度却照报不误（实测）。把它算进来，透明窗口会盖到苹果菜单和 app 菜单上。收起的项左边的也都被收起了，到它为止。
        // 被系统忽略的项（窗口宽过半个屏幕）occlusionState 反而报 .visible（实测），也要排除，否则会盖到 app 菜单上。
        let screenFrame = toggle.button?.window?.screen?.frame ?? .zero
        let screenLeft = screenFrame.minX
        var right = door.minX - lastChain.gap
        for index in lastChain.indices {
            guard let window = fillers[index].button?.window, window.occlusionState.contains(.visible),
                  window.frame.width * 2 <= screenFrame.width
            else { break }
            right -= window.frame.width
        }
        // 门和补位项之间夹着图标时，那个图标退出后补位项会往右挪 gap 那么多，而这里还按旧的 gap 算，会往左多盖出 gap，
        // 盖到 app 菜单上。所以左边也让出 gap：宁可少盖一点，也不能吞掉别人的点击。
        let left = max(right + lastChain.gap, screenLeft)
        guard door.minX - lastChain.gap - left > 1 else { return catcher.park() }
        catcher.cover(NSRect(x: left, y: door.minY, width: door.minX - lastChain.gap - left, height: door.height),
                      above: toggle.button?.window)
    }

    /// 收起时每个补位项要多宽，第一个紧挨门（或紧挨插在门左边的图标）。
    ///
    /// macOS 26：最外侧的补位项设成 10000 宽，它左边的图标就被挤出屏幕。
    ///
    /// macOS 27（在 27.2 上实测）：
    /// - 窗口宽度（length 加上图标间距）超过半个屏幕的状态栏项会被系统直接忽略，不起任何作用。
    /// - 放不下的图标会被系统从最左边开始收起来，几个状态栏项的宽度是加在一起算的。
    /// - 收起后留在门左边的补位项如果放不下，它自己也会被收进去，空位上就会出现系统的「«」。
    ///
    /// 所以补位项加起来不能小于空余空间最大的那块屏幕的空余空间（freeSpaces 是各屏幕空余空间的上限），
    /// 左边的图标就一定放不下，会被收起来。紧挨门的那一项只取「最小的空余空间 − 单项上限」，
    /// 它左边的项每个取一个上限。每块屏幕上，系统从左边收起外侧的补位项，
    /// 直到放得下为止，剩下的正好占住空位。只有一块屏幕时，就是外侧一项取上限、紧挨门的一项补差额。
    /// 一项最宽能多宽：窗口（length 加图标间距）不能超过最窄屏幕的一半，否则系统忽略这个宽度。
    nonisolated static func fillerCap(narrowestScreen: CGFloat, itemPadding: CGFloat) -> CGFloat {
        (narrowestScreen / 2 - 10 - itemPadding).rounded(.down)
    }

    static func fillerWidths(freeSpaces: [CGFloat], narrowestScreen: CGFloat, count: Int, tightestHasNotch: Bool = false,
                             itemPadding: CGFloat = 16) -> [CGFloat] {
        guard count > 0 else { return [] }
        guard #available(macOS 27, *) else {
            return Array(repeating: 0, count: count - 1) + [10_000]
        }
        // 「半个屏幕」比的是窗口宽度，也就是 length 再加上图标间距。只按 length 算，间距 4 时 950 → 954 能用，
        // 间距 16（系统默认）时 950 → 966 超过 960，被系统忽略，图标一个也藏不住（1920 宽屏幕上实测）。
        let cap = fillerCap(narrowestScreen: narrowestScreen, itemPadding: itemPadding)
        guard cap > 0 else { return Array(repeating: 0, count: count) }
        guard count > 1 else { return [cap] }
        // 空余空间比上限还小时（刘海屏上总是这样：刘海右边不到半个屏幕），紧挨门的一项不能取 0：
        // 那样门旁边就没有看得见的补位项，外侧那项放不下被收起，空位上会冒出「«」。
        // 刘海右边没有 app 菜单，紧挨门的一项正好占满就行；没有刘海的屏幕左边还有苹果菜单和 app 菜单，
        // 占满就挤不下了，所以只占三分之一，剩下的交给外侧的项：外侧项放不下会被系统收起，它左边的图标也一起收起，照样藏得住。
        let minFree = max(0, (freeSpaces.min() ?? 0).rounded(.down))
        // 空余空间刚过上限时 minFree - cap 只剩几点，门左边几乎没有能点的空白。没有刘海的屏幕上外侧那项反正放不下
        // （左边还有苹果菜单和 app 菜单），紧挨门的一项多占一点不影响隐藏，所以至少留 100 点（不超过下面那种情况的三分之一）。
        let floor = min(100, (min(minFree, cap) / 3).rounded(.down))
        let inner = minFree > cap
            ? min(cap, tightestHasNotch ? minFree - cap : max(floor, minFree - cap))
            : (tightestHasNotch ? minFree : (minFree / 3).rounded(.down))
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
        // 先写紧挨门的那一项。展开时其余几项同时写；收起时其余几项晚 0.25 秒再写。
        // 这样两个方向都是同一种动画：收起时图标往左滑走、在左边淡出，展开时从左边滑回来，
        // 不会冒出系统的「«」。别的顺序会让动画时而原地淡化、时而滑动，有时还闪出「«」，
        // 取决于系统处理这几次改动的先后（每种写法各录 12 次以上逐帧统计过）。
        let force = symbol != doorSymbol
        if !force, pendingLengths == nil,
           zip(fillers, fillerLengths).allSatisfy({ $0.length == $1 }) {
            return // 原地重算结果没变：什么都不写，也不要当成一次动画
        }
        pendingLengths?.cancel()
        lastApply = .now
        // 「紧挨门的那一项」按实际位置算，不一定是 fillers[0]：用户 ⌘ 拖过门或别的图标后，
        // 补位项可能被分到门的两边（实测出现过 [补位3][补位2][门][天气][补位1][补位0]）。
        let lead = lastChain?.indices.first ?? 0
        // 切换（开↔关）时每项都写，哪怕值没变：没变的那几次写入也是这套动画顺序的一部分，
        // 跳过它们，展开时偶尔会变成原地淡入（16 次里 2 次，实测）。
        // 只有原地重算（换屏、门移动）时才跳过没变的，免得白白重排一次菜单栏、放一遍动画。
        let write = { (item: NSStatusItem, length: CGFloat) in if force || item.length != length { item.length = length } }
        write(fillers[lead], fillerLengths[lead])
        let rest = DispatchWorkItem { [weak self, fillers] in
            for (index, length) in fillerLengths.enumerated() where index != lead { write(fillers[index], length) }
            self?.pendingLengths = nil
        }
        if fillerLengths.allSatisfy({ $0 <= Self.restLength }) {
            rest.perform()
        } else {
            pendingLengths = rest
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250), execute: rest)
        }
        if doorSymbol != symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
            let first = doorView.image == nil
            doorSymbol = symbol
            doorSwap?.cancel()
            let swap = DispatchWorkItem { [doorView] in
                if !first {
                    // 两张门图之间轻轻交叉淡化。SF Symbols 的替换动画对这两个符号会先缩小再放大，动作太大（逐帧看过）。
                    let fade = CATransition()
                    fade.type = .fade
                    fade.duration = 0.2
                    fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    doorView.layer?.add(fade, forKey: "door")
                }
                doorView.image = image
            }
            doorSwap = swap
            // 门的动作跟着图标走：展开时先开门，图标再滑进来；收起时等图标滑走了再关门。
            // 收起时门旁边的图标约 0.15 秒滑出视线，整段动画约 0.5 秒（逐帧量过）：0.25 秒后开始 0.2 秒的淡化，
            // 门正好在动画结束时关上。
            if first || symbol == "door.left.hand.open" {
                swap.perform()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250), execute: swap)
            }
        }
        toggle.button?.setAccessibilityLabel(label)
        toggle.button?.toolTip = "\(label)\n" + L("右键：设置", "Right-click: Settings")
    }

    /// 用完就收：光标离开菜单栏、也没有菜单或面板开着，持续 1 秒就收起。
    /// 不用固定的几秒：用户正在看某个图标弹出的面板时不该收，离开后也不该再让人等。
    private func scheduleAutoHide(minimumDelay: Int = 0, waitForVisit: Bool = false) {
        autoHideTask?.cancel()
        // 关了「用完自动收起」，因为新 app 而自动展开的那一次照样要收回去，不然抽屉就一直开着了。
        guard autoHide || minimumDelay > 0 else { return }
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minimumDelay))
            var visited = !waitForVisit
            var idleSince: ContinuousClock.Instant?
            while let self, !Task.isCancelled {
                // 「到过菜单栏」只看光标：从访达双击重新打开时，第二下还没松开也算「在用」，但人还没过来。
                if Self.isPointerInMenuBar() { visited = true }
                if Self.isMenuBarInUse() {
                    idleSince = nil
                } else if !visited {
                    idleSince = nil
                } else if let since = idleSince {
                    if ContinuousClock.now - since >= .seconds(1) {
                        if hide() { return }
                        // 收不起来（比如门被拖到了补位项左边）：别每 0.25 秒空转，隔几秒再试。
                        // 刚 ⌘ 拖过就收不起来，多半是把门拖过头了，说一声；不然用户只看到抽屉一直开着。
                        if needsArrangeCheck {
                            needsArrangeCheck = false
                            showHint(Self.doorTooFarLeftHint)
                        }
                        try? await Task.sleep(for: .seconds(3))
                        idleSince = nil
                    }
                } else {
                    idleSince = .now
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// 菜单栏的高度：刘海屏的菜单栏比 thickness 高；菜单栏设为自动隐藏时 visibleFrame 不扣菜单栏，所以取两者较大的。
    private static func menuBarHeight(on screen: NSScreen?) -> CGFloat {
        guard let screen else { return NSStatusBar.system.thickness }
        // 刘海屏的菜单栏和刘海一样高；菜单栏自动隐藏时 visibleFrame 不扣菜单栏，就靠 safeAreaInsets 补上。
        return max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
    }

    private static func isPointerInMenuBar() -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
                ?? NSScreen.screens.first(where: { isPoint(mouse, on: $0) })
        else { return false }
        return mouse.y >= screen.frame.maxY - menuBarHeight(on: screen)
    }

    /// 光标顶到屏幕最上沿时，y 正好等于 frame.maxY，NSRect.contains 不算在内。
    /// 而把光标甩到最顶上正是最常见的用菜单栏的方式，所以上沿要算进来。
    private static func isPoint(_ point: NSPoint, on screen: NSScreen) -> Bool {
        let frame = screen.frame
        return point.x >= frame.minX && point.x < frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }

    /// 用户是不是还在用菜单栏：光标在菜单栏上，或者开着菜单，或者开着从菜单栏弹出来的面板。
    /// 按着鼠标也算在用：⌘ 拖图标整理时，可能先把图标拖到菜单栏下面再拖回来。
    private static func isMenuBarInUse() -> Bool {
        // 自己的对话框（修复确认、间距说明）开着时也不收：它在 modalPanel 层，不算在菜单和面板里。
        isPointerInMenuBar() || NSEvent.pressedMouseButtons != 0 || NSApp.modalWindow != nil || isMenuOrPanelOpen()
    }

    /// 有没有开着的菜单，或者从菜单栏弹出来的面板（不算 Dew 自己的）。
    private static func isMenuOrPanelOpen() -> Bool {
        // 读窗口的层级、位置、所属进程不需要屏幕录制权限。
        // 菜单在 popUpMenu 层级（Dew 自己的设置菜单也算：开着它时不该在背后收起）；
        // 菜单栏 app 的弹出面板（比如天气、magpie）在 statusWindow 层级，挂在菜单栏下面（实测）。
        // 面板要满足：上边在菜单栏下沿附近（有的带阴影留白，低十几点，magpie 低 12pt，所以留 24pt），
        // 横向在这块屏幕上。贴在菜单栏里面的窗口不算（macOS 26 的状态栏项、刘海工具就在那儿），常驻的悬浮窗也不算。
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        let myPID = Int(ProcessInfo.processInfo.processIdentifier)
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { window in
            guard let level = window[kCGWindowLayer as String] as? Int,
                  window[kCGWindowOwnerName as String] as? String != "Window Server"
            else { return false }
            if level == menuLevel { return true }
            guard level >= statusLevel, level < menuLevel,
                  window[kCGWindowOwnerPID as String] as? Int != myPID,
                  let dict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict), bounds.height > 1
            else { return false }
            // CG 坐标原点在主屏左上角，y 向下。
            return NSScreen.screens.contains { screen in
                let top = mainHeight - screen.frame.maxY
                let barBottom = top + menuBarHeight(on: screen)
                return bounds.minY >= barBottom - 4 && bounds.minY <= barBottom + 24
                    && bounds.maxX > screen.frame.minX && bounds.minX < screen.frame.maxX
            }
        }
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
        // Dew 不在前台，transient 气泡不会因为点别处而关闭；抢前台又会打断用户。
        // 所以监听鼠标：在哪里按下都关掉（全局监听鼠标不需要辅助功能权限）。
        // Esc 只有 Dew 在前台时收得到：监听别的 app 里的按键要「输入监控」权限，Dew 不要任何权限。
        // 所以气泡过一会儿也会自己关掉。
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        // 刚弹出时手上的点击还没停（比如收起是自动的，人正在下面的窗口里点），这时点别处不关，免得还没看清就没了。
        let shownAt = ContinuousClock.now
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor in
                guard ContinuousClock.now - shownAt >= .milliseconds(1500) else { return }
                self?.closeHint()
            }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask.union(.keyDown)) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53 else { return event } // Esc
                closeHint()
                return nil
            }
            // 双击门时，第一下弹出的气泡不让第二下关掉：第二下照常算连击，被 doorPressed 忽略。
            if ContinuousClock.now - shownAt < Self.multiClickWindow { return event }
            closeHint(byPress: true)
            return event
        }
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { self?.closeHint() }
        }
        hint = (popover, [global, local].compactMap { $0 }, timeout)
    }

    private func closeHint(byPress: Bool = false) {
        guard let hint else { return }
        hint.popover.close()
        hint.monitors.forEach(NSEvent.removeMonitor)
        hint.timeout.cancel()
        self.hint = nil
        if byPress { hintDismissedByPress = .now }
    }

    /// 这一下按下刚刚关掉了提示气泡：只算关气泡。
    private func pressOnlyDismissedHint() -> Bool {
        guard let at = hintDismissedByPress else { return false }
        hintDismissedByPress = nil
        return ContinuousClock.now - at < .milliseconds(300)
    }

    // MARK: 点击与菜单

    @objc private func hiddenAreaClicked() {
        lastDoorClickForOutside()
        if pressOnlyDismissedHint() { return }
        if isHidden { show() }
    }

    /// 刚点过门或抽屉：紧接着的第二下（双击）穿过已经让开的透明窗口落到菜单栏上，不能当成「点外面」再收回去。
    private func lastDoorClickForOutside() {
        lastAreaClick = .now
    }

    @objc private func toggleClicked() {
        let event = NSApp.currentEvent
        doorPressed(isRight: event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true)
    }

    /// 点门：直接点在门上（按住 ⌘、或菜单栏可能藏着时），或者点在盖着门的透明窗口上。
    private func doorPressed(isRight: Bool) {
        lastDoorClickForOutside()
        // 右键照样弹菜单（提示里正是让人右键点门）；只有左键才「只算关气泡」。
        // 「只关气泡」的这一下也算进连击：不然三击时第三下会越过连击判断，把刚收起的又展开。
        if pressOnlyDismissedHint(), !isRight { lastDoorClick = .now; return }
        if isRight {
            showMenu()
        } else if let last = lastDoorClick, ContinuousClock.now - last < Self.multiClickWindow {
            lastDoorClick = .now // 一串连击（三击也是）都算同一次：每一下都续上时间
            // 双击、三击只算一次：多点的那几下会让图标刚往左滑出去又弹回来（逐帧看过）。
            // macOS 27 上转发给菜单栏按钮的点击不带连击次数（clickCount 总是 1，实测），所以按时间判断。
            return
        } else {
            lastDoorClick = .now
            if isHidden {
                show()
            } else if !hide(userInitiated: true) {
                // 不弹居中的对话框：它会抢前台、打断手上的事。在门下面说一句就够了。
                showHint(Self.doorTooFarLeftHint)
            }
        }
    }

    static let doorTooFarLeftHint = L("门被拖到了隐藏区的左边，没法收起。\n按住 ⌘ 把门往右拖回原处；找不到原处的话，右键点门选「修复隐藏区…」。",
                                      "The door was dragged left of the hidden area, so it can’t hide.\nHold ⌘ and drag the door back to the right, or right-click it and choose “Repair Hidden Area…”.")

    /// 临时挂上菜单再模拟点击，菜单由系统按菜单栏的标准位置和样式从门下面弹出，
    /// 返回后摘掉，否则左键也会弹菜单。
    private func showMenu() {
        toggle.menu = makeMenu()
        toggle.button?.performClick(nil)
        toggle.menu = nil
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()

        let autoHideItem = menu.addItem(withTitle: L("用完自动收起", "Hide Automatically"), action: #selector(toggleAutoHide), keyEquivalent: "")
        autoHideItem.target = self
        autoHideItem.state = autoHide ? .on : .off
        autoHideItem.toolTip = L("光标离开菜单栏、也没有菜单或面板开着时，1 秒后收起",
                                 "Hide 1 second after the pointer leaves the menu bar and no menu or panel is open")

        let spacing = NSMenu()
        let current = Spacing.current
        for preset in Spacing.allCases {
            let item = spacing.addItem(withTitle: preset.title, action: #selector(setSpacing(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = preset == current ? .on : .off
        }
        menu.addItem(withTitle: L("图标间距", "Icon Spacing"), action: nil, keyEquivalent: "").submenu = spacing

        if adjacentFillerCount() < fillers.count {
            menu.addItem(withTitle: L("修复隐藏区…", "Repair Hidden Area…"), action: #selector(rebuildLayout), keyEquivalent: "").target = self
        }

        let login = menu.addItem(withTitle: L("开机启动", "Launch at Login"), action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off

        menu.addItem(.separator())
        menu.addItem(withTitle: L("使用说明", "How to Use"), action: #selector(showHelp), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("退出侧幕", "Quit Dew"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    /// 门左边一个挨一个的补位项有几个，全部 4 个才是完好的。收起时补位项的位置不可信，用上次收起时认出的那串。
    private func adjacentFillerCount() -> Int {
        // 刚展开、补位项还在往回缩时位置也不可信（窗口还宽，右边伸到门右边），同样用上次那串。
        if isHidden || fillersShrinking {
            return lastChain?.indices.count ?? fillers.count
        }
        guard let door = toggle.button?.window?.frame else { return fillers.count }
        // 从门左边最近的补位项数起（门和它之间夹一个图标不算拆散，那只要把图标往左挪一格），数连着的有几个。
        // 被系统收进「«」的项（app 菜单太长）不算拆散，见 hide()。
        let doorVisible = toggle.button?.window?.occlusionState.contains(.visible) == true
        let windows = fillers.compactMap { $0.button?.window }
        let squeezed = doorVisible ? windows.filter { !$0.occlusionState.contains(.visible) }.count : 0
        var right: CGFloat?
        var count = 0
        let frames = windows.filter { !doorVisible || $0.occlusionState.contains(.visible) }.map(\.frame)
            .filter { $0.maxX <= door.minX + 2 && abs($0.maxY - door.maxY) <= 1 }
            .sorted { $0.minX > $1.minX }
        for frame in frames {
            guard abs((right ?? frame.maxX) - frame.maxX) <= 2 else { return count }
            count += 1
            right = frame.minX
        }
        return count + squeezed
    }

    /// 补位项被拆散后没法挪回去（系统不让程序移动状态栏项），只能让门和补位项整组换新名字重建：
    /// 整组新建时系统会把它们挨着排在所有图标的最左边（实测），代价是要把想藏的图标重新拖到门左边。
    @objc private func rebuildLayout() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = L("修复隐藏区？", "Repair the hidden area?")
        alert.informativeText = L("门和看不见的边界会重建，排到菜单栏图标的最左边。之后要按住 ⌘，把想藏的图标重新拖到门的左边。",
                                  "The door and its invisible edge are rebuilt at the far left of your menu bar icons. Afterwards, hold ⌘ and drag the icons you want hidden back to the left of the door.")
        alert.addButton(withTitle: L("修复", "Repair"))
        alert.addButton(withTitle: L("取消", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        defaults.set(defaults.integer(forKey: "layoutGeneration") + 1, forKey: "layoutGeneration")
        defaults.set(true, forKey: "justRebuilt")
        defaults.removeObject(forKey: "splitHintShown")
        // 状态栏项只在启动时建，所以重新打开自己。等这个进程退出再打开，否则会被当成「再打开一次」。
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; sleep 0.3; /usr/bin/open \"$0\"",
                              Bundle.main.bundlePath, String(getpid())]
        try? relaunch.run()
        NSApp.terminate(nil)
    }

    @objc private func toggleAutoHide() {
        autoHide.toggle()
        autoHideTask?.cancel()
        if !isHidden { scheduleAutoHide() }
    }

    @objc private func setSpacing(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let preset = Spacing(rawValue: raw),
              preset != Spacing.current
        else { return }
        preset.apply()
        // 点回这次登录时正在用的间距，就是撤销刚才的改动，不用注销，别再提示。
        guard preset != spacingAtLaunch else { return }
        alert(L("图标间距已保存", "Icon spacing saved"),
              L("所有 app 的菜单栏图标都会用这个间距，注销并重新登录后生效。",
                "All menu bar icons will use this spacing after you log out and back in."))
    }

    /// 启动时的间距设置（间距要重新登录才生效，所以这就是现在菜单栏上实际用的）。
    private let spacingAtLaunch = Spacing.current

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
                // 在系统设置里关掉过的话，register 不报错，只是等用户批准：不说一声，看起来就像点了没反应。
                if service.status == .requiresApproval { askToApproveLoginItem() }
            }
        } catch {
            alert(L("无法修改开机启动", "Couldn’t change Launch at Login"), error.localizedDescription)
        }
    }

    private func askToApproveLoginItem() {
        let alert = NSAlert()
        alert.messageText = L("需要在系统设置里允许", "Allow Dew in System Settings")
        alert.informativeText = L("在「登录项与扩展」里打开侧幕，就会开机启动。",
                                  "Turn Dew on in Login Items & Extensions to launch it at login.")
        alert.addButton(withTitle: L("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L("取消", "Cancel"))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { SMAppService.openSystemSettingsLoginItems() }
    }

    @objc private func showHelp() {
        alert(L("使用说明", "How to Use"), L("""
        按住 ⌘ 拖动菜单栏图标，放到门左边的图标会被隐藏。拖的时候隐藏的图标会先露出来。

        展开：点门，或点门左边的空白处。
        收起：再点门，或点菜单栏上别的地方；用完离开菜单栏，也会自动收起。
        右键点击门：设置。

        常驻后台、永远不想看到的图标，可以在“系统设置 → 菜单栏”里直接关掉。
        """, """
        Hold ⌘ and drag menu bar icons: icons placed left of the door are hidden. While you drag, the hidden icons show up first.

        Show: click the door, or the empty space left of it.
        Hide: click the door again, or anywhere else in the menu bar; it also hides by itself when you leave the menu bar.
        Right-click the door: settings.

        Icons you never want to see can be turned off in System Settings → Menu Bar.
        """))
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
        case .compact: L("紧凑", "Compact")
        case .medium: L("适中", "Medium")
        case .system: L("系统默认", "System Default")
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

    /// 和 Controller.userItemSpacing 一样先看本机、再看所有机器的设置。
    static var current: Spacing? {
        let stored = [kCFPreferencesCurrentHost, kCFPreferencesAnyHost].lazy.compactMap { host in
            CFPreferencesCopyValue(keys[0] as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, host) as? Int
        }.first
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
        // 恢复系统默认时，所有机器那一层的设置也要清掉，否则读到的还是它。
        if value == nil {
            for key in Self.keys {
                CFPreferencesSetValue(key as CFString, nil, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            }
            CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
    }
}

/// 盖在隐藏区空白上的透明面板：不抢前台、不出现在任何列表里，只接住按下。
final class ClickCatcher: NSPanel {
    /// 参数：是不是右键。左键展开，右键和右键点门一样弹设置菜单。
    private let onPress: (Bool) -> Void

    init(onPress: @escaping (Bool) -> Void) {
        self.onPress = onPress
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // 全透明的地方，鼠标默认会穿透过去；显式设成 false 才接得住。
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        setAccessibilityElement(false)
        contentView = PressView { [weak self] isRight in self?.onPress(isRight) }
    }

    var toolTip: String? {
        get { contentView?.toolTip }
        set { if contentView?.toolTip != newValue { contentView?.toolTip = newValue } }
    }

    /// 该不该接点击（cover 之后、park 之前）。实际接不接还要看 ⌘ 有没有按着。
    private var active = false

    func modifiersChanged() {
        if active { ignoresMouseEvents = NSEvent.modifierFlags.contains(.command) }
    }

    /// 位置没变，重新开始接点击。
    func resume() {
        active = true
        ignoresMouseEvents = NSEvent.modifierFlags.contains(.command)
    }

    /// 留在原地，只是不接点击。不拿掉窗口：在菜单栏动画中途加、撤窗口会让下一次展开变成原地淡入（38 次里 9 次），
    /// 透明又不接点击的窗口留着没有任何影响。
    func park() {
        guard active || !ignoresMouseEvents else { return } // 已经不接点击就什么都不动
        active = false
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func cover(_ rect: NSRect, above window: NSWindow?) {
        active = true
        ignoresMouseEvents = NSEvent.modifierFlags.contains(.command)
        // 只在真的变了时才写：设置 level 即使值一样，也会让窗口服务器重排一次窗口，在菜单栏动画中途重排会打乱动画。
        let wanted = NSWindow.Level(rawValue: (window?.level.rawValue ?? NSWindow.Level.statusBar.rawValue) + 1)
        if level != wanted { level = wanted }
        if frame != rect { setFrame(rect, display: false) }
        if !isVisible { orderFrontRegardless() }
    }

    private final class PressView: NSView {
        let onPress: (Bool) -> Void
        init(onPress: @escaping (Bool) -> Void) { self.onPress = onPress; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onPress(event.modifierFlags.contains(.control)) }
        override func rightMouseDown(with event: NSEvent) { onPress(true) }
    }
}

/// 界面文字跟随系统语言：系统首选中文时用中文，其余用英文。按 app 自带的本地化（en、zh-Hans）来选，不用另设语言选项。
func L(_ chinese: String, _ english: String) -> String {
    Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? chinese : english
}

// 要在建任何状态栏项之前写进 Dew 自己的偏好设置（比全局设置优先），见文件开头的说明。
for key in ["NSStatusItemSpacing", "NSStatusItemSelectionPadding"] where UserDefaults.standard.persistentDomain(
    forName: Bundle.main.bundleIdentifier ?? "")?[key] as? Int != 0 {
    UserDefaults.standard.set(0, forKey: key)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = Controller()
app.delegate = controller
app.run()
