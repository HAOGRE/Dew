import AppKit
import ServiceManagement

// Dew（侧幕）：把开关图标左边的菜单栏图标退到「侧幕」后面，点一下再显示。
//
// 原理：开关左边紧挨着几个看不见的状态栏项（补位项）。收起时把它们撑宽，
// 它们左边的图标就没有位置了，系统会把这些图标收起来；宽度恢复成 1 点，图标就回来了。
// 开关自己的宽度从不改变，所以切换时开关不动也不闪，只有被隐藏的图标滑进滑出。
// 每个补位项要多宽见 fillerWidths。
//
// 图标间距：系统给每个状态栏项的窗口两边各加半个间距，长度为 0 的项也一样（间距 16 时就是 16 点宽）。
// 补位项展开时要是也占这么宽，开关左边就会空出一段，被隐藏的图标挨不到开关。这个设置每个 app 启动时各读各的
// （实测），所以 Dew 只把自己的间距设成 0：补位项真的变成 1 点宽（好区分各自位置），
// 开关再把用户的间距加回自己的宽度里，看起来和别的图标间距一样。别的 app 不受影响。

/// 菜单栏开关图标样式：全部以单色矢量模板（isTemplate = true）绘制，零外部图片资源，自动跟随深浅色壁纸与菜单栏半透明材质。
enum IconStyle: String, CaseIterable {
    case door
    case pocket
    case dewdrop
    case dots
    case chevron

    var title: String {
        switch self {
        case .door: L("门", "Door")
        case .pocket: L("吞吐舱", "Pocket")
        case .dewdrop: L("露珠", "Dewdrop")
        case .dots: L("圆点", "Dots")
        case .chevron: L("箭头", "Chevron")
        }
    }

    /// 统一封装在 16×16pt NSCustomImageRep 模板画布内（不直接暴露 NSImageSymbolRepProvider），
    /// 既保证菜单栏与 NSMenu 内各样式光学中心与列宽 100% 一致，也避免被 macOS 27 的自动隐藏符号策略吞掉。
    func image(isOpen: Bool, label: String) -> NSImage {
        let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            switch self {
            case .door:
                let name = isOpen ? "door.left.hand.open" : "door.left.hand.closed"
                let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
                if let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
                    Self.drawCentered(sym)
                } else {
                    Self.strokePocket(isOpen: isOpen)
                }
            case .pocket:
                Self.strokePocket(isOpen: isOpen)
            case .dewdrop:
                let name = isOpen ? "drop" : "drop.fill"
                let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .regular)
                if let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
                    Self.drawCentered(sym)
                } else {
                    Self.strokePocket(isOpen: isOpen)
                }
            case .dots:
                Self.fillDots(isOpen: isOpen)
            case .chevron:
                let name = isOpen ? "chevron.right" : "chevron.left"
                let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                if let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
                    Self.drawCentered(sym)
                } else {
                    Self.strokePocket(isOpen: isOpen)
                }
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = label
        return img
    }

    private static func drawCentered(_ symbol: NSImage) {
        let s = symbol.size
        symbol.draw(in: NSRect(x: (16 - s.width) / 2, y: (16 - s.height) / 2, width: s.width, height: s.height))
    }

    /// 吞吐舱（⫿ ↔ ]）：收起时是闭合圆角舱体，展开时是朝左张开的横向右卡槽，2x Retina 半点坐标对齐。
    private static func strokePocket(isOpen: Bool) {
        let lw: CGFloat = 1.35
        if !isOpen {
            NSColor.black.setStroke()
            let box = NSBezierPath(roundedRect: NSRect(x: 3.5, y: 2.5, width: 9.0, height: 11.0), xRadius: 2.2, yRadius: 2.2)
            box.lineWidth = lw
            box.stroke()
            let inner = NSBezierPath()
            inner.move(to: NSPoint(x: 6.5, y: 5.2))
            inner.line(to: NSPoint(x: 6.5, y: 10.8))
            inner.lineWidth = lw
            inner.lineCapStyle = .round
            inner.stroke()
        } else {
            NSColor.black.setStroke()
            let path = NSBezierPath()
            let r: CGFloat = 2.2
            let leftX: CGFloat = 6.5
            let rightX: CGFloat = 12.5
            let bottomY: CGFloat = 2.5
            let topY: CGFloat = 13.5
            path.move(to: NSPoint(x: leftX, y: topY))
            path.line(to: NSPoint(x: rightX - r, y: topY))
            path.appendArc(withCenter: NSPoint(x: rightX - r, y: topY - r), radius: r, startAngle: 90, endAngle: 0, clockwise: true)
            path.line(to: NSPoint(x: rightX, y: bottomY + r))
            path.appendArc(withCenter: NSPoint(x: rightX - r, y: bottomY + r), radius: r, startAngle: 0, endAngle: -90, clockwise: true)
            path.line(to: NSPoint(x: leftX, y: bottomY))
            path.lineWidth = lw
            path.lineCapStyle = .round
            path.stroke()

            NSColor.black.withAlphaComponent(0.42).setStroke()
            let inner = NSBezierPath()
            inner.move(to: NSPoint(x: 4.25, y: 5.5))
            inner.line(to: NSPoint(x: 4.25, y: 10.5))
            inner.lineWidth = lw
            inner.lineCapStyle = .round
            inner.stroke()
        }
    }

    /// 圆点（••• ↔ •）：收起时浓缩为三颗圆点，展开时化作一颗安静的分界锚点。
    private static func fillDots(isOpen: Bool) {
        if !isOpen {
            NSColor.black.setFill()
            for x: CGFloat in [3.5, 8.0, 12.5] {
                let r: CGFloat = 1.35
                NSBezierPath(ovalIn: NSRect(x: x - r, y: 8.0 - r, width: r * 2, height: r * 2)).fill()
            }
        } else {
            NSColor.black.withAlphaComponent(0.7).setFill()
            let r: CGFloat = 1.45
            NSBezierPath(ovalIn: NSRect(x: 8.0 - r, y: 8.0 - r, width: r * 2, height: r * 2)).fill()
        }
    }
}

/// 隐藏区与开关之间的几何诊断结论（纯值类型，便于完备单元测试）。
enum LayoutIssue: Equatable {
    /// 开关被拖到了所有补位项左边，完全无法收起。
    case doorDraggedLeft
    /// 开关被单独往右拖走了（或与补位项之间隔开了多个图标的距离），补位项还留在左边。
    case doorDraggedRight(gap: CGFloat)
    /// 单个图标落在了补位项和开关之间的夹缝里。
    case singleIconBetween(gap: CGFloat)
    /// 4 个补位项本身被别的图标或开关拆成了两截。
    case splitFillers
}

struct LayoutAnalysis: Equatable {
    let indices: [Int]
    let span: CGFloat
    let gap: CGFloat
    let chainCount: Int
    let issue: LayoutIssue?
}

enum LayoutCheck: Equatable {
    case ready(LayoutAnalysis)
    case blocked(LayoutIssue?)
}

struct FillerSnapshot: Equatable {
    let index: Int
    let frame: NSRect
    let isVisible: Bool
}

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    // 同时新建的一组状态栏项，系统会按创建顺序从右往左紧挨着排（macOS 27.2 实测）。
    // 所以先建门，再建补位项，排出来就是 [补位项3][补位项2][补位项1][补位项0][门]。
    private let toggle = NSStatusBar.system.statusItem(withLength: NSStatusBar.system.thickness + Controller.doorPadding)
    /// 开关图标画在这里而不是 button.image：这样开关切换时两张图能交叉淡化，而不是一下跳变。
    private let doorView = NSImageView()
    /// 看不见的补位项。macOS 27 上每项不能超过半个屏幕宽（见 fillerWidths），
    /// 4 项能覆盖最宽屏幕不超过最窄屏幕约两倍的多显示器组合。
    /// 4 项一直都在、一直挨着门：展开时每项只有 1 点宽（自己的图标间距是 0，见文件开头），这 4 点从门的左边距里扣掉。
    /// 以前按屏幕摘掉用不着的项、需要时再按原名字补回来，补回来的项会回到摘掉时的位置，
    /// 那时用户可能已经把图标拖到了那儿的右边，项就和门分开了，宽屏上藏不住（实测）。
    private var fillers = (0 ..< 4).map { _ in NSStatusBar.system.statusItem(withLength: Controller.restLength) }
    /// 补位项「收起来」时的长度。自己的间距是 0，长度 0 的项就是 0 宽，几项会报同一个位置，分不清谁挨着谁；留 1 点。
    nonisolated static let restLength: CGFloat = 1
    /// 单个图标的最大合理宽度阈值（含紧凑/默认间距）：超过此距离说明中间隔了不止一个普通图标，或是把开关单独往右拖走了。
    nonisolated static let singleIconMaxGap: CGFloat = 72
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
    /// 本次 ⌘ 整理开始前门与最右补位项的位置，用来准确识别「用户是不是单独把门往右拖走了」。
    private var arrangeStart: (doorMinX: CGFloat, fillerMaxX: CGFloat?)?
    private var doorDraggedRightInLastArrange = false
    private var lastGapWasDoorDrag = false
    /// 刚 ⌘ 拖过图标：下一次收起（不管是点门还是自动收起）要检查一遍摆得对不对，不对就提示。
    /// 只在点门时检查的话，开着「用完自动收起」（默认）就永远没有提示，图标没藏住也不知道为什么。
    private var needsArrangeCheck = false
    private var edgeTask: Task<Void, Never>?
    private var newAppEdgeTask: Task<Void, Never>?
    /// 收起期间若需要刷新左边界，推迟到下次展开再重建，避免在收起态增删状态栏项干扰菜单栏布局。
    private var edgeNeedsRefresh = false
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
    private var lastActiveAppID: String?
    private var wasMenuBarAutoHidden = false
    private var leadCheckTask: Task<Void, Never>?
    private var splitHintShownThisLaunch = false
    private var shownIconState: (style: IconStyle, isOpen: Bool)?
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
    private var spaceRecheckTask: Task<Void, Never>?
    private var onboardingTask: Task<Void, Never>?
    /// 看不见的「左边界」：新建的状态栏项会被系统放在所有图标的最左边（实测），
    /// 所以展开时它的位置就是被隐藏图标的左边缘。从它到门，就是「抽屉」的范围。
    private var edge: NSStatusItem?
    /// 收起后 0.7 秒内被藏图标滑过与淡出停留的保护区间：独立保存区间与截止时刻，
    /// 这样「离开菜单栏自动收起」时光标再移回菜单栏也能立刻由 alignGhostCatcher 盖上。
    private var ghostSpan: (rect: NSRect, until: ContinuousClock.Instant)?
    private var ghostTask: Task<Void, Never>?
    private lazy var ghostCatcher = ClickCatcher { [weak self] isRight in
        if isRight { self?.hintDismissedByPress = nil; self?.showMenu() } else { self?.hiddenAreaClicked() }
    }
    /// 收起时盖在空白上的透明窗口。按在状态栏项上，系统一定会画胶囊高亮；
    /// 按在这个窗口上，状态栏项根本收不到这次按下，也就不会亮。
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
    /// 按住 ⌘ 整理图标时浮现在最外侧补位项左边缘的 1pt 分界微标线（独立穿透浮层，绝不给补位 NSStatusItem 设 image，
    /// 否则 macOS 27 的 MenuBarAgent 会把补位项当成可显示图标并在门旁长期挤出系统的「«」折叠按钮）。
    private lazy var arrangeGuide = ArrangeGuide()

    /// 用完自动收起。旧版本存的是秒数（autoHideDelay），0 表示关闭，沿用这个选择。
    private var autoHide: Bool {
        get { defaults.object(forKey: "autoHide") as? Bool ?? (defaults.object(forKey: "autoHideDelay") as? Int != 0) }
        set { defaults.set(newValue, forKey: "autoHide") }
    }

    /// 菜单栏开关图标样式（默认门，可在右键菜单切换为吞吐舱、露珠、圆点）。
    private var iconStyle: IconStyle {
        get { defaults.string(forKey: "iconStyle").flatMap(IconStyle.init(rawValue:)) ?? .door }
        set { defaults.set(newValue.rawValue, forKey: "iconStyle") }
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
        lastActiveAppID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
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
                    let wasHidden = self.isHidden
                    if wasHidden, Self.isPointerInMenuBar() { self.show() }
                    self.snapshotArrangeOrigin(wasCollapsedOrShrinking: wasHidden || self.fillersShrinking)
                    self.updateArrangeGuide()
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
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated(_:)),
                                                          name: NSWorkspace.didActivateApplicationNotification, object: nil)
        // 睡醒、屏幕醒来：外接屏可能晚一会儿才回来，菜单栏重排过，按换屏处理一遍；光标状态也重新判断。
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke), name: name, object: nil)
        }
        // 收起时门右边的图标变多变少（别的 app 加了图标、在系统设置里关掉了几个），门会跟着左右移，
        // 门左边的空余空间就变了：变大会漏出被隐藏的图标，变小会挤出「«」。所以门一动就原地重算。
        if let window = toggle.button?.window {
            NotificationCenter.default.addObserver(self, selector: #selector(doorMoved), name: NSWindow.didMoveNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(doorOcclusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            wasMenuBarAutoHidden = window.screen.map(Self.menuBarMayBeHidden(on:)) ?? false
        }
        fillers.forEach(observe(filler:))
        for monitor in [
            // 按着键拖出菜单栏时只有 dragged / up，没有 moved。
            NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]) { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerMoved() }
            },
            NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated {
                    if event.type == .leftMouseUp { self?.finishArrangingIfNeeded() }
                    self?.pointerMoved()
                }
                return event
            },
        ] { if let monitor { moveMonitors.append(monitor) } }
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
            guard event.modifierFlags.contains(.command) else { return }
            MainActor.assumeIsolated {
                guard let self, Self.isPointerInMenuBar(), self.pressIsArranging else { return }
                if !self.arranging {
                    self.arranging = true
                    if self.arrangeStart == nil {
                        self.snapshotArrangeOrigin(wasCollapsedOrShrinking: self.isHidden || self.fillersShrinking)
                    }
                }
                if self.isHidden { self.show() }
                self.updateArrangeGuide()
            }
        }
        // 按住 ⌘ 时四个透明窗口都让开：⌘ 拖门、⌘ 拖图标要按到真正的状态栏项上，并亮出隐形边界微标线。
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
                self?.finishArrangingIfNeeded()
            }
        }

        show()
        hideWhenSettled()
        // 第一次运行或刚修复过，整组是新建的，会排在所有图标的左边，什么都还没隐藏，告诉用户下一步做什么。
        let justRebuilt = defaults.bool(forKey: "justRebuilt")
        if isFirstRun || justRebuilt {
            defaults.removeObject(forKey: "justRebuilt")
            onboardingTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5)) // 等门在菜单栏上排好
                guard let self, !Task.isCancelled else { return }
                self.showHint(justRebuilt ? L("""
                隐藏区已经重建好了。
                按住 ⌘，把要藏的图标拖到开关左边（不要把开关往右拖）。
                """, """
                The hidden area has been rebuilt.
                Hold ⌘ and drag icons you want hidden to the left of Dew (don’t drag Dew right).
                """) : L("""
                按住 ⌘，把不常用的菜单栏图标拖到左边即可藏起
                （请拖图标到左边，不要直接把开关往右拖）。

                左键：展开或收起　右键：设置与图标样式
                """, """
                Hold ⌘ and drag rarely used menu bar icons to the left of Dew
                (drag icons left—don’t drag Dew itself to the right).

                Click: show or hide　Right-click: settings & icon style
                """))
            }
        }
    }

    // MARK: 整理辅助与边界情况

    private func snapshotArrangeOrigin(wasCollapsedOrShrinking: Bool) {
        guard let doorMinX = toggle.button?.window?.frame.minX else { return }
        if wasCollapsedOrShrinking {
            // 收起态或补位项缩回动画中，门的坐标恒定不变，补位项缩稳后的右边缘就是 doorMinX - gap。
            arrangeStart = (doorMinX, doorMinX - (lastChain?.gap ?? 0))
        } else {
            let fillerMaxX = fillers.compactMap { $0.button?.window?.frame.maxX }
                .filter { $0 <= doorMinX + 2 }.max()
            arrangeStart = (doorMinX, fillerMaxX)
        }
    }

    private func finishArrangingIfNeeded() {
        guard arranging else { return }
        arranging = false
        needsArrangeCheck = true
        let origin = arrangeStart
        arrangeStart = nil
        edgeTask?.cancel()
        edgeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600)) // 等系统把图标落位
            guard let self, !Task.isCancelled else { return }
            if let origin, let doorNow = self.toggle.button?.window?.frame.minX {
                let fillerNow = self.fillers.compactMap { $0.button?.window?.frame.maxX }
                    .filter { $0 <= doorNow + 2 }.max()
                let doorDelta = doorNow - origin.doorMinX
                let fillerDelta = (fillerNow ?? 0) - (origin.fillerMaxX ?? doorNow)
                if doorDelta > 12 && (doorDelta - fillerDelta) > 12 {
                    self.doorDraggedRightInLastArrange = true
                    self.lastGapWasDoorDrag = true
                }
            }
            self.requestEdgeRefresh()
            self.updateArrangeGuide()
        }
    }

    /// 仅当展开态下用户在菜单栏按住 ⌘ 整理图标时，在最外侧补位项处显示一道 1pt 穿透分界微标线；
    /// 绝不修改补位项自身的 button.image（macOS 27 MenuBarAgent 会把带 image 的透明状态栏项计入溢出并冒出「«」）。
    private func updateArrangeGuide() {
        let showGuide = !isHidden && !fillersShrinking && barRevealed && NSEvent.modifierFlags.contains(.command)
        guard showGuide, let doorWindow = toggle.button?.window else {
            arrangeGuide.hide()
            return
        }
        let door = doorWindow.frame
        let candidates = fillers.compactMap { filler -> NSRect? in
            guard let win = filler.button?.window, win.occlusionState.contains(.visible),
                  win.frame.maxX <= door.minX + 2, abs(win.frame.maxY - door.maxY) <= 1, win.frame.width <= 8
            else { return nil }
            return win.frame
        }.sorted { $0.minX > $1.minX }

        var outerFrame: NSRect?
        for frame in candidates {
            if let prev = outerFrame, abs(prev.minX - frame.maxX) > 2 { break }
            outerFrame = frame
        }
        guard let target = outerFrame else {
            arrangeGuide.hide()
            return
        }
        let tickHeight: CGFloat = 12
        let rect = NSRect(x: target.minX, y: target.midY - tickHeight / 2, width: 1, height: tickHeight)
        arrangeGuide.show(at: rect, above: doorWindow)
    }

    private static let fillerNotifications: [Notification.Name] = [
        NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeOcclusionStateNotification,
    ]

    func configure(filler: NSStatusItem) {
        guard let button = filler.button else { return }
        button.target = self
        button.action = #selector(hiddenAreaClicked)
        // 和门一样按下就响应：图标马上开始滑进来。
        // 注意：绝不能给补位项设置 button.image 或 title——macOS 27 MenuBarAgent 会将任何带 image 的状态栏项视为可展示图标，
        // 一旦外侧补位项撑宽就会触发系统溢出指示器「«」常驻在门左边（实测加 1×12 透明图即把门左推 34pt 并冒出「«」）。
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
        if NSEvent.modifierFlags.contains(.command) { updateArrangeGuide() }
    }

    nonisolated static let minShrinkableLeadLength: CGFloat = 64
    nonisolated static let minInnerScale: CGFloat = 1.0 / 16

    /// 判定是否应当把紧挨门的补位项减半以消除门旁的「«」：
    /// 必须确认门自身处于当前屏幕可见菜单栏内（doorVisible && doorOnScreen），且 leadLength / innerScale 不低于最小下限
    /// （绝不缩到 5pt 这类既挡不住 « 又把 « 拉到门边的尺寸）；
    /// 若当前屏幕菜单栏可能自动隐藏（全屏或系统自动隐藏），还须光标已在菜单栏驻留放稳（>=700ms），防止菜单栏滑入/上滑过渡帧误触。
    nonisolated static func shouldShrinkLeadFiller(
        isHidden: Bool,
        chainCount: Int,
        leadLength: CGFloat,
        innerScale: CGFloat,
        doorVisible: Bool,
        doorOnScreen: Bool,
        leadVisible: Bool,
        menuBarMayHide: Bool,
        pointerRevealedMenuBar: Bool
    ) -> Bool {
        guard isHidden, chainCount > 1, leadLength >= minShrinkableLeadLength, innerScale > minInnerScale else { return false }
        guard doorVisible, doorOnScreen, !leadVisible else { return false }
        if menuBarMayHide && !pointerRevealedMenuBar { return false }
        return true
    }

    private func hasPointerRevealedMenuBar(on screen: NSScreen) -> Bool {
        guard Self.isPointerInMenuBar(),
              let entered = bandEnteredAt, entered.screen == screen,
              ContinuousClock.now - entered.at >= .milliseconds(700)
        else { return false }
        return true
    }

    /// 紧挨门的补位项被系统收起了，门旁边就是系统的「«」。这通常是因为前台 app 的菜单太长，或者刘海旁边太挤，
    /// 事先量不到。所以收起二段动画全部落定后再看一眼：两次采样均确认它没摆出来，就把它缩小一半再算，直到摆得下（外侧的项照样把图标挤走）。
    /// 只在补位项不止一个且菜单栏本身真实可见时这样做：全屏收起菜单栏时门和补位项一起不可见，绝不能当成溢出。
    private func checkLeadFiller() {
        guard isHidden, let lastChain, lastChain.indices.count > 1, let lead = lastChain.indices.first,
              fillers[lead].length >= Self.minShrinkableLeadLength, innerScale > Self.minInnerScale,
              leadCheckTask == nil,
              let doorWindow = toggle.button?.window, doorWindow.occlusionState.contains(.visible),
              let screen = doorWindow.screen, Self.isDoorOnScreen(doorWindow)
        else { return }
        if Self.menuBarMayBeHidden(on: screen) {
            guard Self.isPointerInMenuBar() else { return }
            if bandEnteredAt?.screen != screen { bandEnteredAt = (screen, .now) }
        }
        // 已经在等就不重新计时：门右边的读数每秒都在变，每次都重来，这个检查就永远轮不到。
        leadCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700)) // 等这一轮重排和二段动画结束
            guard let self, !Task.isCancelled else { return }
            // 二段延迟写入未完成或刚落笔还在动画中时，继续等到整套动画放完再采样。
            while pendingLengths != nil || (lastApply.map { ContinuousClock.now - $0 < .milliseconds(650) } ?? false) {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, isHidden else { leadCheckTask = nil; return }
            }
            @MainActor func canShrinkNow() -> Bool {
                guard let currentChain = self.lastChain, currentChain.indices.first == lead,
                      let doorWin = self.toggle.button?.window,
                      let leadWin = self.fillers[lead].button?.window
                else { return false }
                let screen = doorWin.screen
                let mayHide = screen.map(Self.menuBarMayBeHidden(on:)) ?? true
                let revealed = screen.map(self.hasPointerRevealedMenuBar(on:)) ?? false
                return Self.shouldShrinkLeadFiller(
                    isHidden: self.isHidden,
                    chainCount: currentChain.indices.count,
                    leadLength: self.fillers[lead].length,
                    innerScale: self.innerScale,
                    doorVisible: doorWin.occlusionState.contains(.visible),
                    doorOnScreen: Self.isDoorOnScreen(doorWin),
                    leadVisible: leadWin.occlusionState.contains(.visible),
                    menuBarMayHide: mayHide,
                    pointerRevealedMenuBar: revealed
                )
            }
            guard canShrinkNow() else { leadCheckTask = nil; return }
            // 两次采样确认：排除全屏菜单栏刚启动上滑那 1~2 帧里补位项比门早失去 .visible 的瞬态误判。
            try? await Task.sleep(for: .milliseconds(150))
            leadCheckTask = nil
            guard !Task.isCancelled, canShrinkNow() else { return }
            innerScale /= 2
            _ = recollapse()
        }
    }

    nonisolated static func resolveAutoHiddenTransition(
        wasAutoHidden: Bool,
        screenMayHide: Bool?,
        innerScale: CGFloat
    ) -> (isAutoHidden: Bool, shouldResetScale: Bool) {
        // screenMayHide == nil 表示门的窗口当前不在任何屏幕上（全屏菜单栏收起在屏幕外），此时处于自动隐藏态，绝不能覆盖为 false。
        guard let mayHide = screenMayHide else {
            return (true, false)
        }
        let reset = wasAutoHidden && !mayHide && innerScale < 1
        return (mayHide, reset)
    }

    private func refreshAutoHiddenState() {
        let screenMayHide = toggle.button?.window?.screen.map(Self.menuBarMayBeHidden(on:))
        let transition = Self.resolveAutoHiddenTransition(
            wasAutoHidden: wasMenuBarAutoHidden,
            screenMayHide: screenMayHide,
            innerScale: innerScale
        )
        wasMenuBarAutoHidden = transition.isAutoHidden
        if transition.shouldResetScale {
            innerScale = 1
            if isHidden { _ = recollapse() }
        }
    }

    @objc private func doorOcclusionChanged() {
        refreshAutoHiddenState()
        alignCatcher()
        updateArrangeGuide()
        if toggle.button?.window?.occlusionState.contains(.visible) == true {
            checkLeadFiller()
        }
    }

    @objc private func spaceChanged() {
        barRevealed = false
        pointerInBand = false
        bandEnteredAt = nil // 切到全屏空间时光标可能本来就在顶上，菜单栏要重新等它放下来
        alignCatcher()
        updateArrangeGuide()
        pointerMoved() // 光标没动也重新判断一次
        // 同一 app 进入/退出全屏动画途中，通知可能早于窗口状态落定；动画落定后再复核一次，
        // 若是从全屏回到常驻菜单栏桌面（同一 app 未触发 appActivated 切换），顺带恢复可能缩过的 innerScale。
        spaceRecheckTask?.cancel()
        spaceRecheckTask = Task { [weak self] in
            for delay in [400, 900] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, !Task.isCancelled else { return }
                self.pointerInBand = false
                self.pointerMoved()
                self.refreshAutoHiddenState()
            }
        }
    }

    @objc private func woke() {
        spaceChanged()
        screensChanged()
    }

    @objc private func appActivated(_ notification: Notification) {
        spaceChanged()
        let activeID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
        // Dew 自己弹框激活、或关闭面板回到同一个前台 app 时，菜单栏宽度没变，不要白白把 innerScale 重置回 1 再闪一次「«」。
        guard activeID != Bundle.main.bundleIdentifier else { return }
        defer { lastActiveAppID = activeID }
        guard activeID != lastActiveAppID else { return }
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
            updateArrangeGuide()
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
        if barRevealed != wasRevealed {
            if barRevealed { refreshAutoHiddenState() }
            alignCatcher()
            updateArrangeGuide()
        }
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
        edgeNeedsRefresh = false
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

    /// 只在展开态重建左边界；若已收起则记下标记，留到下次展开时再建，避免在收起态改动状态栏项。
    private func requestEdgeRefresh() {
        if isHidden {
            edgeNeedsRefresh = true
        } else {
            makeEdge()
        }
    }

    /// 展开状态下，抽屉在屏幕上的范围：从左边界到门的右边缘。拿不到时返回 nil。
    /// 左边界被系统收起时（隐藏的图标太多，展开后菜单栏放不下），抽屉就一直伸到状态栏区域的最左边：
    /// 有刘海是刘海右边缘，没有就是屏幕左边缘。
    private var drawerFrame: NSRect? {
        guard let doorFrame = toggle.button?.window?.frame, doorFrame.width > 0,
              let screen = toggle.button?.window?.screen
        else { return nil }
        var left = screen.auxiliaryTopRightArea?.minX ?? screen.frame.minX
        if let edgeWindow = edge?.button?.window, edgeWindow.occlusionState.contains(.visible),
           edgeWindow.frame.width > 0, abs(edgeWindow.frame.maxY - doorFrame.maxY) <= 1,
           edgeWindow.frame.minX < doorFrame.minX {
            left = edgeWindow.frame.minX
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
            try? await Task.sleep(for: .milliseconds(220))
            guard let self, !Task.isCancelled, !isHidden, !Self.isMenuOrPanelOpen() else { return }
            hide()
        }
    }

    /// 只看可能有菜单栏图标的 app。XPC 服务（存储面板、WebKit）、框架里的辅助进程（浏览器和 Electron 的渲染进程）
    /// 也会出现在运行列表里，不过滤的话，第一次打开存储面板就会展开 20 秒，莫名其妙。
    /// 嵌在别的 app 里的登录项要留着：天气、iStat Menus 的菜单栏图标就是这种（实测）。
    nonisolated static func mayShowMenuBarIcon(_ app: NSRunningApplication) -> Bool {
        guard app.activationPolicy != .prohibited, let path = app.bundleURL?.path else { return false }
        return !path.hasSuffix(".xpc") && !path.contains(".xpc/") && !path.contains(".framework/")
    }

    /// 去掉重复的，保留第一次出现的顺序。
    nonisolated static func unique(_ ids: [String]) -> [String] {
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
        // 有些 app 过几秒才创建图标，所以 10 秒后再建一次（若已收起则自动推迟到下次展开）。
        requestEdgeRefresh()
        newAppEdgeTask?.cancel()
        newAppEdgeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, !Task.isCancelled else { return }
            self.requestEdgeRefresh()
        }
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
            var visibleTicks = 0
            for attempt in 0... {
                let fastPoll = attempt < 50 || (visibleTicks > 0 && visibleTicks < 50)
                try? await Task.sleep(for: .milliseconds(fastPoll ? 100 : 1000))
                guard let self, !Task.isCancelled else { return }
                if isHidden { return }
                // 全屏空间或自动隐藏菜单栏尚未露面时，门本身不可见，此时既不能收起，也不消耗「前 30 次等待全部补位项就位」的额度；
                // 否则在全屏应用里后台启动 Dew 超过 3 秒后，第一次露出菜单栏可能只认出 1 个补位项就锁进 lastChain，在门旁冒出「«」。
                guard let doorWin = toggle.button?.window,
                      doorWin.occlusionState.contains(.visible),
                      Self.isDoorOnScreen(doorWin)
                else {
                    previous = []
                    continue
                }
                visibleTicks += 1
                // 连着两次读到的位置一样，才算排好了。
                let layout = ([toggle] + fillers).map { $0.button?.window?.frame ?? .zero }
                defer { previous = layout }
                guard layout == previous else { continue }
                // 还没建好窗口的项报 .zero，两次都是 .zero 也算「一样」。在菜单栏真实可见的前 30 次采样内等全部项都有位置且可见，
                // 否则只认出一项就收，会把它当成整串记下来（之后一直只用一项，app 菜单一长就冒「«」）。
                if visibleTicks <= 30 {
                    if layout.contains(where: { $0.width <= 0 }) { continue }
                    if fillers.contains(where: { $0.button?.window?.occlusionState.contains(.visible) != true }) { continue }
                }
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

    // MARK: 布局几何纯计算

    /// 分析门与补位项的几何关系。返回 .blocked 表示窗口尚未排好、门自身被挤进 « 或门被拖到了全部补位项左边（无法收起）。
    nonisolated static func analyzeLayout(
        doorFrame: NSRect,
        doorVisible: Bool,
        fillers: [FillerSnapshot],
        totalFillers: Int,
        doorMovedRight: Bool
    ) -> LayoutCheck {
        guard doorFrame.width > 0, doorVisible else { return .blocked(nil) }

        // app 菜单太长（或刘海屏右边太窄）时，系统从左往右把放不下的项收进「«」：先是被藏的图标，再是外侧的补位项。
        // 被收起的项窗口还在菜单栏那一条上，但 occlusionState 没有 .visible，位置也乱了（挪到别处、几项叠在同一处，实测）。
        // 它们不是被用户拆散的，只是暂时摆不下：不参与找链，最后接在链的外侧。
        let squeezed = fillers.filter { !$0.isVisible }.map(\.index)
        let leftOfDoor = fillers
            .filter(\.isVisible)
            .filter { $0.frame.minX < doorFrame.minX && abs($0.frame.maxY - doorFrame.maxY) <= 1 }
            .sorted { $0.frame.minX > $1.frame.minX }

        guard let nearest = leftOfDoor.first else {
            let hasRightFiller = fillers.contains {
                $0.isVisible && $0.frame.minX >= doorFrame.minX && abs($0.frame.maxY - doorFrame.maxY) <= 1
            }
            // 若所有补位项都被长菜单挤进了「«」且右边没有可见补位项，并不是用户把门拖到了左边。
            return .blocked((squeezed.isEmpty || hasRightFiller) ? .doorDraggedLeft : nil)
        }

        var chain = [nearest]
        for entry in leftOfDoor.dropFirst() {
            guard let last = chain.last, abs(last.frame.minX - entry.frame.maxX) <= 2 else { break }
            chain.append(entry)
        }

        // 刚创建、还没排进菜单栏的项，窗口宽度是 0，或者几项报的是同一个位置（实测启动时出现过），这时位置不可信。
        let xs = leftOfDoor.map(\.frame.minX)
        guard chain.allSatisfy({ $0.frame.width > 0 }), Set(xs).count == xs.count else {
            return .blocked(nil)
        }

        // 只有链一直连到最外侧时，被收起的才是它的延续（它们只会是最外侧的几项）；链在中途断了就是真的拆散了。
        let chainReachesEnd = chain.count == leftOfDoor.count
        let indices = chain.map(\.index) + (chainReachesEnd ? squeezed : [])
        let span = doorFrame.minX - (chain.last?.frame.minX ?? doorFrame.minX)
        let gap = max(0, doorFrame.minX - nearest.frame.maxX)

        let issue: LayoutIssue?
        if gap > 2 {
            if doorMovedRight || gap > singleIconMaxGap {
                issue = .doorDraggedRight(gap: gap)
            } else {
                issue = .singleIconBetween(gap: gap)
            }
        } else if indices.count < totalFillers {
            issue = .splitFillers
        } else {
            issue = nil
        }

        return .ready(LayoutAnalysis(indices: indices, span: span, gap: gap, chainCount: chain.count, issue: issue))
    }

    /// 计算收起后 0.7 秒内保护淡出中图标不被误点的矩形：
    /// - 右边界扣掉 gap，绝不盖住夹在门和补位项之间的可见图标；
    /// - 左边界绝不越过刘海右边缘（刘海屏）或左侧苹果/应用主菜单安全区（非刘海屏）；
    /// - 当被藏图标过多导致 edge 被挤进 «（edgeVisible == false）时，保守覆盖门左侧紧挨门的补位项扫过区段（避开左侧 460pt 菜单区）。
    nonisolated static func slidingIconsShieldRect(
        doorFrame: NSRect,
        edgeFrame: NSRect?,
        edgeVisible: Bool,
        screenFrame: NSRect,
        notchRightX: CGFloat?,
        leadLength: CGFloat,
        gap: CGFloat
    ) -> NSRect? {
        let right = doorFrame.minX - max(0, gap)
        let left: CGFloat
        if edgeVisible, let edgeFrame, abs(edgeFrame.maxY - doorFrame.maxY) <= 1, edgeFrame.maxX < doorFrame.minX {
            let minSafeLeft = notchRightX ?? min(edgeFrame.minX, screenFrame.minX + 160)
            left = max(minSafeLeft, edgeFrame.maxX - leadLength)
        } else if leadLength > 1 {
            let fallbackSafeLeft = notchRightX ?? (screenFrame.minX + 460)
            left = max(fallbackSafeLeft, right - leadLength)
        } else {
            return nil
        }
        guard right - left > 1 else { return nil }
        return NSRect(x: left, y: doorFrame.minY, width: right - left, height: doorFrame.height)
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
        ghostSpan = nil
        ghostCatcher.park()
        innerScale = 1
        isHidden = false
        if edgeNeedsRefresh { makeEdge() }
        apply(fillerLengths: fillers.map { _ in Self.restLength }, isOpen: true,
              label: L("隐藏菜单栏图标", "Hide menu bar icons"))
        alignCatcher()
        updateArrangeGuide()
        placeCatcher()
        scheduleAutoHide(minimumDelay: minimumDelay, waitForVisit: waitForVisit)
    }

    nonisolated static func resolvedChainForHide(
        analysis: LayoutAnalysis,
        previousChain: (indices: [Int], span: CGFloat, gap: CGFloat)?,
        needsArrangeCheck: Bool
    ) -> (indices: [Int], span: CGFloat, gap: CGFloat) {
        if !needsArrangeCheck, let prev = previousChain,
           analysis.gap <= 2, prev.gap <= 2,
           analysis.indices.count < prev.indices.count {
            return (prev.indices, max(analysis.span, prev.span), analysis.gap)
        }
        return (analysis.indices, analysis.span, analysis.gap)
    }

    /// 返回 false 表示门左边没有可用补位项，没有隐藏。
    @discardableResult
    private func hide(userInitiated: Bool = false) -> Bool {
        // 没隐藏成功时不能取消自动收起，否则就再也不会自动收起了。
        guard let toggleWindow = toggle.button?.window, Self.isDoorOnScreen(toggleWindow) else { return false }
        let toggleFrame = toggleWindow.frame

        // 刚展开不到半秒就又收起（且这期间没有重新 ⌘ 拖动过图标）：补位项还在往回缩，沿用上次认出的那串。
        // 若刚 ⌘ 拖过图标（needsArrangeCheck == true），绝不能用旧的 lastChain，必须等缩完按新位置实测。
        if fillersShrinking, !needsArrangeCheck, lastChain != nil {
            guard collapse() else { return false }
            autoHideTask?.cancel()
            outsideClickTask?.cancel()
            screensTask?.cancel()
            doorMoveTask?.cancel()
            return true
        }

        let snapshots = fillers.indices.compactMap { index -> FillerSnapshot? in
            guard let window = fillers[index].button?.window else { return nil }
            return FillerSnapshot(index: index, frame: window.frame,
                                  isVisible: window.occlusionState.contains(.visible))
        }
        let result = Self.analyzeLayout(
            doorFrame: toggleFrame,
            doorVisible: toggleWindow.occlusionState.contains(.visible),
            fillers: snapshots,
            totalFillers: fillers.count,
            doorMovedRight: doorDraggedRightInLastArrange || lastGapWasDoorDrag
        )

        let analysis: LayoutAnalysis
        switch result {
        case .blocked:
            return false
        case let .ready(found):
            analysis = found
        }
        if analysis.gap <= 2 { lastGapWasDoorDrag = false }

        let previousChain = lastChain
        let resolved = Self.resolvedChainForHide(
            analysis: analysis,
            previousChain: previousChain,
            needsArrangeCheck: needsArrangeCheck
        )
        lastChain = resolved
        guard collapse() else {
            lastChain = previousChain
            return false
        }
        autoHideTask?.cancel()
        outsideClickTask?.cancel()
        screensTask?.cancel()
        doorMoveTask?.cancel()

        let diagnose = userInitiated || needsArrangeCheck
        needsArrangeCheck = false
        doorDraggedRightInLastArrange = false

        if diagnose, let issue = analysis.issue {
            switch issue {
            case .doorDraggedRight:
                showHint(L("""
                开关被单独往右拖走了，隐藏边界还留在左边，中间隔开的图标不会收起。
                按住 ⌘ 把开关拖回左边原处（改把图标往左边拖），或右键选「修复隐藏区…」。
                """, """
                Dew was dragged right on its own, leaving the hidden boundary behind.
                Hold ⌘ and drag Dew back left (drag icons left instead), or right-click and choose “Repair Hidden Area…”.
                """))
            case .singleIconBetween:
                showHint(L("""
                紧挨开关左边的图标还没越过隐藏边界，没有藏起来。
                想藏起它：按住 ⌘ 再往左拖一格；想常驻显示：拖到开关右边。
                """, """
                The icon right next to Dew hasn’t crossed the hidden boundary yet.
                To hide it, hold ⌘ and drag it one slot further left; to keep it visible, drag it right of Dew.
                """))
            case .splitFillers:
                guard resolved.indices.count < fillers.count else { break }
                if analysis.chainCount == 1 ? !splitHintShownThisLaunch : !defaults.bool(forKey: "splitHintShown") {
                    defaults.set(true, forKey: "splitHintShown")
                    splitHintShownThisLaunch = true
                    showHint(L("隐藏区的边界被拆散了，有时可能藏不全。\n右键点开关，选「修复隐藏区…」可以重建。",
                               "The edge of the hidden area got split up, so some icons may not hide.\nRight-click Dew and choose “Repair Hidden Area…” to rebuild it."))
                }
            case .doorDraggedLeft:
                showHint(Self.doorTooFarLeftHint)
            }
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
            let scaled = max(Self.restLength, (lengths[lead] * innerScale).rounded(.down))
            var freed = lengths[lead] - scaled
            lengths[lead] = scaled
            let cap = Self.fillerCap(narrowestScreen: NSScreen.screens.map(\.frame.width).min() ?? 0, itemPadding: itemPadding())
            for index in lastChain.indices.dropFirst() where freed > 0 {
                let added = min(freed, max(0, cap - lengths[index]))
                lengths[index] += added
                freed -= added
            }
        }
        if !isHidden {
            armGhostShield(lengths: lengths, lead: lastChain.indices.first, gap: lastChain.gap, on: screen)
        }
        isHidden = true
        updateArrangeGuide()
        apply(fillerLengths: lengths, isOpen: false,
              label: L("显示隐藏的菜单栏图标", "Show hidden menu bar icons"))
        alignCatcher() // 空隙那块马上让开（补位项要撑开了）；淡出保护挡板按光标状态立即就位；抽屉那块等动画放完再对准
        pointerMoved()
        placeCatcher()
        checkLeadFiller()
        return true
    }

    /// 记录收起后 0.7 秒内淡出图标的保护区域，无论此次收起是点门触发还是光标离开菜单栏自动触发：
    /// 光标在外面时先备好区间而不激活窗口；0.7 秒内一旦光标移回菜单栏，alignGhostCatcher 会立即盖上拦住误触。
    private func armGhostShield(lengths: [CGFloat], lead: Int?, gap: CGFloat, on screen: NSScreen) {
        ghostTask?.cancel()
        ghostSpan = nil
        guard let lead, let door = toggle.button?.window?.frame,
              let rect = Self.slidingIconsShieldRect(
                  doorFrame: door,
                  edgeFrame: edge?.button?.window?.frame,
                  edgeVisible: edge?.button?.window?.occlusionState.contains(.visible) == true,
                  screenFrame: screen.frame,
                  notchRightX: screen.auxiliaryTopRightArea?.minX,
                  leadLength: lengths[lead],
                  gap: gap
              )
        else {
            ghostCatcher.park()
            return
        }
        ghostSpan = (rect, .now + .milliseconds(950))
        ghostTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(950))
            guard let self, !Task.isCancelled else { return }
            self.ghostSpan = nil
            self.ghostCatcher.park()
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
            for delay in [650, 250, 500] { // 分别在 650ms（展开）、900ms（二段收起落定）与 1400ms 对准
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, !Task.isCancelled else { return }
                alignCatcher()
                updateArrangeGuide()
            }
        }
    }

    private func modifiersChanged() {
        gapCatcher.modifiersChanged()
        catcher.modifiersChanged()
        doorCatcher.modifiersChanged()
        ghostCatcher.modifiersChanged()
        updateArrangeGuide()
    }

    private func alignCatcher() {
        alignDoorCatcher()
        alignGhostCatcher()
        alignAreaCatcher()
        alignGapCatcher()
    }

    private func alignGhostCatcher() {
        guard isHidden, barRevealed, let ghost = ghostSpan, ContinuousClock.now < ghost.until,
              let window = toggle.button?.window, window.screen != nil,
              window.occlusionState.contains(.visible)
        else { return ghostCatcher.park() }
        ghostCatcher.cover(ghost.rect, above: window)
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
        // 二段写入尚未开始或收起动画放完之前不接点击：动画中途让透明窗口开始接点击，下一次展开会变成原地淡入
        // （交替对照：动画中就接 10/77 次淡入，放完再接 1/66）。这期间由 ghostCatcher 接管被藏图标滑过的区段。
        if pendingLengths != nil || (lastApply.map { ContinuousClock.now - $0 < .milliseconds(600) } ?? false) {
            return catcher.park()
        }
        // 只盖住这一串补位项（它们一个挨一个，中间不会夹着别的图标），从门（或门左边紧挨着的东西）往左铺。
        // 不能直接用各项窗口的 frame：撑宽的项窗口原点不会跟着往左挪，只有宽度对（实测 x=958、宽 954，伸到了门右边）。
        // 只算系统真正摆出来的项：放不下被收起的项窗口 occlusionState 没有 .visible；超过半屏被系统忽略的项也要排除。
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
        let minFree = max(0, (freeSpaces.min() ?? 0).rounded(.down))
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

    /// 补位项平时不显示，宽度怎么变都看不见；门的宽度从不改变，所以不会动。
    private func apply(fillerLengths: [CGFloat], isOpen: Bool, label: String) {
        // 先写紧挨门的那一项。展开时其余几项同时写；收起时其余几项晚 0.25 秒再写。
        // 这样两个方向都是同一种动画：收起时图标往左滑走、在左边淡出，展开时从左边滑回来，不会冒出系统的「«」。
        let targetState = (style: iconStyle, isOpen: isOpen)
        let stateChanged = shownIconState?.isOpen != isOpen
        if !stateChanged, shownIconState?.style == targetState.style, pendingLengths == nil,
           zip(fillers, fillerLengths).allSatisfy({ $0.length == $1 }) {
            return // 原地重算结果没变：什么都不写，也不要当成一次动画
        }
        pendingLengths?.cancel()
        lastApply = .now
        let lead = lastChain?.indices.first ?? 0
        let write = { (item: NSStatusItem, length: CGFloat) -> Bool in
            guard stateChanged || item.length != length else { return false }
            item.length = length
            return true
        }
        _ = write(fillers[lead], fillerLengths[lead])
        let rest = DispatchWorkItem { [weak self, fillers] in
            var wrote = false
            for (index, length) in fillerLengths.enumerated() where index != lead {
                if write(fillers[index], length) { wrote = true }
            }
            if wrote { self?.lastApply = .now }
            self?.pendingLengths = nil
        }
        if fillerLengths.allSatisfy({ $0 <= Self.restLength }) {
            rest.perform()
        } else {
            pendingLengths = rest
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250), execute: rest)
        }
        updateToggleIcon(isOpen: isOpen, label: label, immediate: isOpen)
        toggle.button?.setAccessibilityLabel(label)
        toggle.button?.toolTip = "\(label)\n" + L("右键：设置", "Right-click: Settings")
        doorCatcher.toolTip = toggle.button?.toolTip
    }

    private func updateToggleIcon(isOpen: Bool, label: String, immediate: Bool) {
        let target = (style: iconStyle, isOpen: isOpen)
        guard shownIconState?.style != target.style || shownIconState?.isOpen != target.isOpen else { return }
        let first = doorView.image == nil
        shownIconState = target
        let image = target.style.image(isOpen: isOpen, label: label)
        doorSwap?.cancel()
        let swap = DispatchWorkItem { [doorView] in
            if !first {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.2
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                doorView.layer?.add(fade, forKey: "door")
            }
            doorView.image = image
        }
        doorSwap = swap
        // 开关动作跟着图标走：展开时先开，图标再滑进来；收起时等图标滑出视线（0.25s）再合上。
        if first || immediate {
            swap.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250), execute: swap)
        }
    }

    /// 用完就收：光标离开菜单栏、也没有菜单或面板开着，持续 1 秒就收起。
    private func scheduleAutoHide(minimumDelay: Int = 0, waitForVisit: Bool = false) {
        autoHideTask?.cancel()
        // 关了「用完自动收起」，因为新 app 而自动展开的那一次照样要收回去，不然抽屉就一直开着了。
        guard autoHide || minimumDelay > 0 else { return }
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minimumDelay))
            var visited = !waitForVisit
            var idleSince: ContinuousClock.Instant?
            while let self, !Task.isCancelled {
                if Self.isPointerInMenuBar() { visited = true }
                if Self.isMenuBarInUse() {
                    idleSince = nil
                } else if !visited {
                    idleSince = nil
                } else if let since = idleSince {
                    if ContinuousClock.now - since >= .seconds(1) {
                        if hide() { return }
                        if needsArrangeCheck {
                            needsArrangeCheck = false
                            doorDraggedRightInLastArrange = false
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
        return max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
    }

    /// 判断状态栏窗口是否正落在所属屏幕可见菜单栏区域内（全屏或自动隐藏菜单栏上滑收起时，窗口会上移到屏幕顶边外）。
    nonisolated static func isBarFrameOnScreen(doorFrame: NSRect, screenFrame: NSRect, menuBarHeight: CGFloat) -> Bool {
        guard doorFrame.width > 0, screenFrame.width > 0 else { return false }
        return doorFrame.maxY <= screenFrame.maxY + 1
            && doorFrame.minY >= screenFrame.maxY - menuBarHeight - 4
            && doorFrame.maxX > screenFrame.minX
            && doorFrame.minX < screenFrame.maxX
    }

    private static func isDoorOnScreen(_ doorWindow: NSWindow) -> Bool {
        guard let screen = doorWindow.screen else { return false }
        return isBarFrameOnScreen(doorFrame: doorWindow.frame, screenFrame: screen.frame, menuBarHeight: menuBarHeight(on: screen))
    }

    private static func isPointerInMenuBar() -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
                ?? NSScreen.screens.first(where: { isPoint(mouse, on: $0) })
        else { return false }
        return mouse.y >= screen.frame.maxY - menuBarHeight(on: screen)
    }

    /// 光标顶到屏幕最上沿时，y 正好等于 frame.maxY，NSRect.contains 不算在内。
    private static func isPoint(_ point: NSPoint, on screen: NSScreen) -> Bool {
        let frame = screen.frame
        return point.x >= frame.minX && point.x < frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }

    /// 用户是不是还在用菜单栏：光标在菜单栏上，或者开着菜单，或者开着从菜单栏弹出来的面板。
    private static func isMenuBarInUse() -> Bool {
        isPointerInMenuBar() || NSEvent.pressedMouseButtons != 0 || NSApp.modalWindow != nil || isMenuOrPanelOpen()
    }

    /// 有没有开着的菜单，或者从菜单栏弹出来的面板（不算 Dew 自己的）。
    private static func isMenuOrPanelOpen() -> Bool {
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
            guard level >= statusLevel, level <= menuLevel + 2,
                  window[kCGWindowOwnerPID as String] as? Int != myPID,
                  let dict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict), bounds.height > 16, bounds.width > 16
            else { return false }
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
        label.preferredMaxLayoutWidth = 310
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
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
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
        if isHidden {
            closeHint()
            show()
        }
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
        if pressOnlyDismissedHint(), !isRight { lastDoorClick = .now; return }
        if isRight {
            showMenu()
        } else if let last = lastDoorClick, ContinuousClock.now - last < Self.multiClickWindow {
            lastDoorClick = .now
            return
        } else {
            lastDoorClick = .now
            if isHidden {
                closeHint()
                show()
            } else if !hide(userInitiated: true) {
                showHint(Self.doorTooFarLeftHint)
            }
        }
    }

    static let doorTooFarLeftHint = L("开关被拖到了隐藏区的左边，没法收起。\n按住 ⌘ 把开关往右拖回原处；找不到原处的话，右键选「修复隐藏区…」。",
                                      "Dew was dragged left of the hidden area, so it can’t hide.\nHold ⌘ and drag Dew back to the right, or right-click it and choose “Repair Hidden Area…”.")

    /// 临时挂上菜单再模拟点击，菜单由系统按菜单栏的标准位置和样式从门下面弹出，返回后摘掉。
    private func showMenu() {
        onboardingTask?.cancel()
        toggle.menu = makeMenu()
        toggle.button?.performClick(nil)
        toggle.menu = nil
    }

    static func makeIconStyleSubmenu(active: IconStyle, target: AnyObject?, action: Selector?) -> NSMenu {
        let styles = NSMenu()
        for style in IconStyle.allCases {
            let item = styles.addItem(withTitle: style.title, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = style.rawValue
            item.image = style.image(isOpen: false, label: style.title)
            // macOS 27 起 NSMenuItem 默认 preferredImageVisibility = .automatic，会自动隐藏 SF Symbols 及选中态（.on）的图标，
            // 导致部分行缺图标、文字左右参差不齐；显式设为 .visible 让每一行始终保留 16×16 图标列并严格对齐。
            if #available(macOS 27.0, *) {
                item.preferredImageVisibility = .visible
            }
            item.state = style == active ? .on : .off
        }
        return styles
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()

        let autoHideItem = menu.addItem(withTitle: L("用完自动收起", "Hide Automatically"), action: #selector(toggleAutoHide), keyEquivalent: "")
        autoHideItem.target = self
        autoHideItem.state = autoHide ? .on : .off
        autoHideItem.toolTip = L("光标离开菜单栏、也没有菜单或面板开着时，1 秒后收起",
                                 "Hide 1 second after the pointer leaves the menu bar and no menu or panel is open")

        let styles = Self.makeIconStyleSubmenu(active: iconStyle, target: self, action: #selector(setIconStyle(_:)))
        menu.addItem(withTitle: L("图标样式", "Icon Style"), action: nil, keyEquivalent: "").submenu = styles

        let spacing = NSMenu()
        let current = Spacing.current
        for preset in Spacing.allCases {
            let item = spacing.addItem(withTitle: preset.title, action: #selector(setSpacing(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = preset == current ? .on : .off
        }
        menu.addItem(withTitle: L("图标间距", "Icon Spacing"), action: nil, keyEquivalent: "").submenu = spacing

        if shouldOfferRepair() {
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

    /// 判断右键菜单是否需要显示「修复隐藏区…」：
    /// 不仅看 4 个补位项彼此有没有被拆散，也看开关和补位项之间是不是已经隔开了别的图标（例如把开关单独往右拖走了）。
    private func shouldOfferRepair() -> Bool {
        if isHidden || fillersShrinking {
            guard let lastChain else { return false }
            return lastChain.indices.count < fillers.count || lastChain.gap > 2
        }
        guard let toggleWindow = toggle.button?.window else { return false }
        let snapshots = fillers.indices.compactMap { index -> FillerSnapshot? in
            guard let window = fillers[index].button?.window else { return nil }
            return FillerSnapshot(index: index, frame: window.frame,
                                  isVisible: window.occlusionState.contains(.visible))
        }
        switch Self.analyzeLayout(
            doorFrame: toggleWindow.frame,
            doorVisible: toggleWindow.occlusionState.contains(.visible),
            fillers: snapshots,
            totalFillers: fillers.count,
            doorMovedRight: doorDraggedRightInLastArrange || lastGapWasDoorDrag
        ) {
        case let .blocked(issue):
            return issue != nil
        case let .ready(analysis):
            return analysis.indices.count < fillers.count || analysis.gap > 2
        }
    }

    /// 补位项被拆散或与开关脱节后没法靠程序挪回去（系统不让程序移动状态栏项），让开关和补位项整组换新名字重建：
    /// 整组新建时系统会把它们挨着排在所有图标的最左边（实测），之后再把想藏的图标拖到左边。
    @objc private func rebuildLayout() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = L("修复隐藏区？", "Repair the hidden area?")
        alert.informativeText = L("开关和看不见的边界会整组重建，排到菜单栏图标的最左边。之后按住 ⌘，把想藏的图标拖到左边即可（不要把开关往右拖）。",
                                  "Dew and its invisible boundary will be rebuilt at the far left of your menu bar icons. Afterwards, hold ⌘ and drag icons you want hidden to its left (don’t drag Dew right).")
        alert.addButton(withTitle: L("修复", "Repair"))
        alert.addButton(withTitle: L("取消", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        defaults.set(defaults.integer(forKey: "layoutGeneration") + 1, forKey: "layoutGeneration")
        defaults.set(true, forKey: "justRebuilt")
        defaults.removeObject(forKey: "splitHintShown")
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

    @objc private func setIconStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let style = IconStyle(rawValue: raw),
              style != iconStyle
        else { return }
        iconStyle = style
        let label = isHidden ? L("显示隐藏的菜单栏图标", "Show hidden menu bar icons")
                             : L("隐藏菜单栏图标", "Hide menu bar icons")
        updateToggleIcon(isOpen: !isHidden, label: label, immediate: true)
    }

    @objc private func setSpacing(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let preset = Spacing(rawValue: raw),
              preset != Spacing.current
        else { return }
        preset.apply()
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
        按住 ⌘ 拖动菜单栏图标，放到侧幕开关左边的图标会被隐藏（请把图标往左拖，不要直接把开关往右拖）。按住 ⌘ 时会自动展开并亮出边界微标线。

        展开：点开关，或点左边的空白处。
        收起：再点开关，或点菜单栏上别的地方；用完离开菜单栏，也会自动收起。
        右键点击：设置、切换图标样式（门 / 吞吐舱 / 露珠 / 圆点 / 箭头）。

        常驻后台、永远不想看到的图标，可以在“系统设置 → 菜单栏”里直接关掉。
        """, """
        Hold ⌘ and drag menu bar icons to the left of Dew to hide them (drag icons left—don’t drag Dew itself right). While holding ⌘, hidden icons expand and a subtle boundary mark appears.

        Show: click Dew, or the empty space left of it.
        Hide: click Dew again, or anywhere else in the menu bar; it also hides automatically when you leave the menu bar.
        Right-click: settings & icon styles (Door / Pocket / Dewdrop / Dots / Chevron).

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

/// 按住 ⌘ 整理图标时指示隐藏区外边界的 1pt 鼠标穿透微标线浮层。
/// 始终保持 ignoresMouseEvents = true，通过 alphaValue 显隐而不反复撤出窗口，既不干扰原生 ⌘ 拖拽也不打乱菜单栏动画。
final class ArrangeGuide: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        alphaValue = 0
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        setAccessibilityElement(false)
        contentView = TickView()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(at rect: NSRect, above window: NSWindow?) {
        let wanted = NSWindow.Level(rawValue: (window?.level.rawValue ?? NSWindow.Level.statusBar.rawValue) + 1)
        if level != wanted { level = wanted }
        if frame != rect { setFrame(rect, display: true) }
        if !isVisible { orderFrontRegardless() }
        if alphaValue != 1 { alphaValue = 1 }
    }

    func hide() {
        if alphaValue != 0 { alphaValue = 0 }
    }

    private final class TickView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            NSColor.labelColor.withAlphaComponent(0.45).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 0.5, yRadius: 0.5).fill()
        }
    }
}

/// 界面文字跟随系统语言：系统首选中文时用中文，其余用英文。按 app 自带的本地化（en、zh-Hans）来选，不用另设语言选项。
func L(_ chinese: String, _ english: String) -> String {
    Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? chinese : english
}

@main
enum DewApp {
    @MainActor
    static func main() {
        // 要在建任何状态栏项之前写进 Dew 自己的偏好设置（比全局设置优先），见文件开头的说明。
        for key in ["NSStatusItemSpacing", "NSStatusItemSelectionPadding"] where UserDefaults.standard.persistentDomain(
            forName: Bundle.main.bundleIdentifier ?? "")?[key] as? Int != 0 {
            UserDefaults.standard.set(0, forKey: key)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = Controller()
        app.delegate = controller
        withExtendedLifetime(controller) {
            app.run()
        }
    }
}
