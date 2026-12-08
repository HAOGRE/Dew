import AppKit
import Testing
@testable import Dew

@Suite("Dew Geometry, Layout & Icon Tests")
struct DewTests {
    // MARK: - 1. 布局几何全排列分类测试

    @Test("完好布局：4 个 1pt 补位项紧贴门左侧")
    func healthyLayout() {
        let door = NSRect(x: 1303, y: 0, width: 34, height: 30)
        let fillers = [
            FillerSnapshot(index: 0, frame: NSRect(x: 1302, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 1, frame: NSRect(x: 1301, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 2, frame: NSRect(x: 1300, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 3, frame: NSRect(x: 1299, y: 0, width: 1, height: 30), isVisible: true),
        ]
        let res = Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        guard case let .ready(analysis) = res else {
            Issue.record("Expected ready, got \(res)")
            return
        }
        #expect(analysis.indices == [0, 1, 2, 3])
        #expect(analysis.gap == 0)
        #expect(analysis.span == 4)
        #expect(analysis.issue == nil)
    }

    @Test("单独把门往右拖过多个图标：4 个补位项留在最左侧抱团，仍准确识别为 doorDraggedRight")
    func doorDraggedRightAcrossMultipleIcons() {
        let door = NSRect(x: 1450, y: 0, width: 34, height: 30)
        let fillers = [
            FillerSnapshot(index: 0, frame: NSRect(x: 1120, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 1, frame: NSRect(x: 1119, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 2, frame: NSRect(x: 1118, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 3, frame: NSRect(x: 1117, y: 0, width: 1, height: 30), isVisible: true),
        ]
        let res = Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        guard case let .ready(analysis) = res else {
            Issue.record("Expected ready")
            return
        }
        #expect(analysis.gap == 329)
        #expect(analysis.issue == .doorDraggedRight(gap: 329))
    }

    @Test("单独把门往右只拖过 1 个图标（40pt），由拖拽位移标志准确区分为 doorDraggedRight")
    func doorDraggedRightAcrossSingleIcon() {
        let door = NSRect(x: 1343, y: 0, width: 34, height: 30)
        let fillers = [
            FillerSnapshot(index: 0, frame: NSRect(x: 1302, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 1, frame: NSRect(x: 1301, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 2, frame: NSRect(x: 1300, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 3, frame: NSRect(x: 1299, y: 0, width: 1, height: 30), isVisible: true),
        ]
        let draggedDoor = Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: true)
        let droppedIcon = Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)

        if case let .ready(a1) = draggedDoor {
            #expect(a1.issue == .doorDraggedRight(gap: 40))
        } else { Issue.record("Expected ready") }

        if case let .ready(a2) = droppedIcon {
            #expect(a2.issue == .singleIconBetween(gap: 40))
        } else { Issue.record("Expected ready") }
    }

    @Test("gap 临界值边界：2pt 为完好，3pt~72pt 为 singleIconBetween，73pt 为 doorDraggedRight")
    func gapThresholds() {
        let fillers = (0 ..< 4).map {
            FillerSnapshot(index: $0, frame: NSRect(x: CGFloat(1000 - $0), y: 0, width: 1, height: 30), isVisible: true)
        }
        // nearest.maxX == 1001
        let at2 = Controller.analyzeLayout(doorFrame: NSRect(x: 1003, y: 0, width: 34, height: 30), doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        let at3 = Controller.analyzeLayout(doorFrame: NSRect(x: 1004, y: 0, width: 34, height: 30), doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        let at72 = Controller.analyzeLayout(doorFrame: NSRect(x: 1073, y: 0, width: 34, height: 30), doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        let at73 = Controller.analyzeLayout(doorFrame: NSRect(x: 1074, y: 0, width: 34, height: 30), doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)

        if case let .ready(a) = at2 { #expect(a.issue == nil) } else { Issue.record("at2") }
        if case let .ready(a) = at3 { #expect(a.issue == .singleIconBetween(gap: 3)) } else { Issue.record("at3") }
        if case let .ready(a) = at72 { #expect(a.issue == .singleIconBetween(gap: 72)) } else { Issue.record("at72") }
        if case let .ready(a) = at73 { #expect(a.issue == .doorDraggedRight(gap: 73)) } else { Issue.record("at73") }
    }

    @Test("补位项被图标拆散成两截（含外侧另有挤进 « 的项）：不拼接外侧 squeezed，识别为 splitFillers")
    func splitFillersWithSqueezedOuter() {
        let door = NSRect(x: 1303, y: 0, width: 34, height: 30)
        let fillers = [
            FillerSnapshot(index: 0, frame: NSRect(x: 1302, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 1, frame: NSRect(x: 1301, y: 0, width: 1, height: 30), isVisible: true),
            // 中间插了一个 36pt 的第三方图标
            FillerSnapshot(index: 2, frame: NSRect(x: 1264, y: 0, width: 1, height: 30), isVisible: true),
            // 最外侧第 3 项被挤进 «
            FillerSnapshot(index: 3, frame: NSRect(x: 0, y: 0, width: 1, height: 30), isVisible: false),
        ]
        let res = Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        guard case let .ready(analysis) = res else {
            Issue.record("Expected ready")
            return
        }
        #expect(analysis.indices == [0, 1])
        #expect(analysis.issue == .splitFillers)
    }

    @Test("门插在补位项中间（[2, 3] 在门左，[0, 1] 在门右）：识别为 splitFillers")
    func doorBetweenFillers() {
        let door = NSRect(x: 1000, y: 0, width: 34, height: 30)
        let fillers = [
            FillerSnapshot(index: 0, frame: NSRect(x: 1040, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 1, frame: NSRect(x: 1039, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 2, frame: NSRect(x: 999, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 3, frame: NSRect(x: 998, y: 0, width: 1, height: 30), isVisible: true),
        ]
        let res = Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        guard case let .ready(analysis) = res else {
            Issue.record("Expected ready")
            return
        }
        #expect(analysis.indices == [2, 3])
        #expect(analysis.issue == .splitFillers)
    }

    @Test("长 App 菜单把外侧 2 个补位项挤进 «：不算拆散，issue 为 nil")
    func squeezedOuterFillersAreHealthy() {
        let door = NSRect(x: 700, y: 0, width: 34, height: 30)
        let fillers = [
            FillerSnapshot(index: 0, frame: NSRect(x: 699, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 1, frame: NSRect(x: 698, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 2, frame: NSRect(x: 0, y: 0, width: 1, height: 30), isVisible: false),
            FillerSnapshot(index: 3, frame: NSRect(x: 0, y: 0, width: 1, height: 30), isVisible: false),
        ]
        let res = Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        guard case let .ready(analysis) = res else {
            Issue.record("Expected ready")
            return
        }
        #expect(analysis.indices.count == 4)
        #expect(analysis.issue == nil)
    }

    @Test("门自身也被超长菜单挤进 «（doorVisible == false）：返回 blocked(nil)，绝不误报 doorDraggedLeft")
    func doorItselfSqueezedDoesNotFalseAlarm() {
        let door = NSRect(x: 500, y: 0, width: 34, height: 30)
        let fillers = (0 ..< 4).map {
            FillerSnapshot(index: $0, frame: NSRect(x: 0, y: 0, width: 1, height: 30), isVisible: false)
        }
        let res = Controller.analyzeLayout(doorFrame: door, doorVisible: false, fillers: fillers, totalFillers: 4, doorMovedRight: false)
        #expect(res == .blocked(nil))
    }

    @Test("门被拖到所有可见补位项左边（即使同时有 1 个补位项 !isVisible）：仍准确识别为 doorDraggedLeft")
    func doorDraggedLeftWithMixedVisibility() {
        let door = NSRect(x: 800, y: 0, width: 34, height: 30)
        let mixed = [
            FillerSnapshot(index: 0, frame: NSRect(x: 850, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 1, frame: NSRect(x: 849, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 2, frame: NSRect(x: 848, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 3, frame: NSRect(x: 0, y: 0, width: 1, height: 30), isVisible: false),
        ]
        #expect(Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: mixed, totalFillers: 4, doorMovedRight: false) == .blocked(.doorDraggedLeft))

        let allSqueezed = (0 ..< 4).map {
            FillerSnapshot(index: $0, frame: NSRect(x: 0, y: 0, width: 1, height: 30), isVisible: false)
        }
        #expect(Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: allSqueezed, totalFillers: 4, doorMovedRight: false) == .blocked(nil))
    }

    @Test("尚未完成布局（门宽为 0 或多个补位项报同一 minX 或跨屏高度不匹配）：安全返回 blocked")
    func unreadyFramesBlocked() {
        let zeroDoor = NSRect(x: 1000, y: 0, width: 0, height: 30)
        #expect(Controller.analyzeLayout(doorFrame: zeroDoor, doorVisible: true, fillers: [], totalFillers: 4, doorMovedRight: false) == .blocked(nil))

        let door = NSRect(x: 1000, y: 0, width: 34, height: 30)
        let overlapping = [
            FillerSnapshot(index: 0, frame: NSRect(x: 999, y: 0, width: 1, height: 30), isVisible: true),
            FillerSnapshot(index: 1, frame: NSRect(x: 999, y: 0, width: 1, height: 30), isVisible: true),
        ]
        #expect(Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: overlapping, totalFillers: 2, doorMovedRight: false) == .blocked(nil))

        let wrongBandY = [
            FillerSnapshot(index: 0, frame: NSRect(x: 999, y: 1080, width: 1, height: 30), isVisible: true),
        ]
        #expect(Controller.analyzeLayout(doorFrame: door, doorVisible: true, fillers: wrongBandY, totalFillers: 1, doorMovedRight: false) == .blocked(.doorDraggedLeft))
    }

    // MARK: - 2. 淡出图标保护罩（ghostCatcher）几何边界测试

    @Test("刘海屏保护罩绝不跨过刘海覆盖左侧 App 菜单")
    func ghostShieldRespectsNotchBoundary() {
        let door = NSRect(x: 1320, y: 0, width: 34, height: 37)
        let edge = NSRect(x: 1080, y: 0, width: 1, height: 37)
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let rect = Controller.slidingIconsShieldRect(
            doorFrame: door, edgeFrame: edge, edgeVisible: true,
            screenFrame: screen, notchRightX: 852, leadLength: 468, gap: 0
        )
        #expect(rect == NSRect(x: 852, y: 0, width: 1320 - 852, height: 37))
    }

    @Test("无刘海屏保护罩扣掉夹缝可见图标（gap），且不侵入左侧苹果/应用主菜单区")
    func ghostShieldRespectsGapAndAppMenuMargin() {
        let door = NSRect(x: 1303, y: 0, width: 34, height: 30)
        let edge = NSRect(x: 420, y: 0, width: 1, height: 30)
        let screen = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let rect = Controller.slidingIconsShieldRect(
            doorFrame: door, edgeFrame: edge, edgeVisible: true,
            screenFrame: screen, notchRightX: nil, leadLength: 380, gap: 58
        )
        #expect(rect == NSRect(x: 160, y: 0, width: 1245 - 160, height: 30))
    }

    @Test("被藏图标过多导致 edge 被挤进 «（!edgeVisible）时，保守覆盖右侧滑道并避开左 460pt 菜单区")
    func ghostShieldFallbackWhenEdgeSqueezed() {
        let door = NSRect(x: 1400, y: 0, width: 34, height: 30)
        let screen = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let rect = Controller.slidingIconsShieldRect(
            doorFrame: door, edgeFrame: nil, edgeVisible: false,
            screenFrame: screen, notchRightX: nil, leadLength: 500, gap: 0
        )
        #expect(rect == NSRect(x: 900, y: 0, width: 500, height: 30))
    }

    @Test("保护宽度不足 1pt 时返回 nil")
    func ghostShieldRejectsDegenerateWidth() {
        let door = NSRect(x: 852, y: 0, width: 34, height: 37)
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let rect = Controller.slidingIconsShieldRect(
            doorFrame: door, edgeFrame: nil, edgeVisible: false,
            screenFrame: screen, notchRightX: 852, leadLength: 0, gap: 0
        )
        #expect(rect == nil)
    }

    // MARK: - 3. 多显示器与半屏上限补位宽度算法测试

    @Test("macOS 27 补位项宽度：单项绝不超过最窄屏幕半屏上限，总和覆盖最宽屏幕")
    @MainActor
    func fillerWidthsMultiDisplayConstraints() {
        let widths = Controller.fillerWidths(
            freeSpaces: [1400, 3080],
            narrowestScreen: 1920,
            count: 4,
            tightestHasNotch: false,
            itemPadding: 0
        )
        #expect(widths.count == 4)
        for w in widths {
            #expect(w <= 950)
        }
        #expect(widths.reduce(0, +) >= 3080)
    }

    @Test("刘海屏空余空间小于上限时，紧挨门的一项精确占满空余空间")
    @MainActor
    func fillerWidthsNotchTightest() {
        let widths = Controller.fillerWidths(
            freeSpaces: [460],
            narrowestScreen: 1512,
            count: 4,
            tightestHasNotch: true,
            itemPadding: 0
        )
        #expect(widths[0] == 460)
        #expect(widths.allSatisfy { $0 <= 746 })
    }

    @Test("无刘海屏空余空间小于上限时，紧挨门的一项占三分之一，留出左侧菜单余量")
    @MainActor
    func fillerWidthsNonNotchBelowCap() {
        let widths = Controller.fillerWidths(
            freeSpaces: [900],
            narrowestScreen: 1920,
            count: 4,
            tightestHasNotch: false,
            itemPadding: 0
        )
        #expect(widths[0] == 300)
        #expect(widths[1] == 950)
    }

    @Test("fillerCap 与极端屏幕/数量参数鲁棒性")
    @MainActor
    func fillerCapAndDegenerateInputs() {
        #expect(Controller.fillerCap(narrowestScreen: 1920, itemPadding: 16) == 934)
        #expect(Controller.fillerCap(narrowestScreen: 1920, itemPadding: 0) == 950)
        #expect(Controller.fillerWidths(freeSpaces: [500], narrowestScreen: 0, count: 4) == [0, 0, 0, 0])
        #expect(Controller.fillerWidths(freeSpaces: [500], narrowestScreen: 1920, count: 0) == [])
        #expect(Controller.fillerWidths(freeSpaces: [500], narrowestScreen: 1920, count: 1, itemPadding: 0) == [950])
    }

    // MARK: - 4. 全部 5 套矢量菜单栏图标样式、真实 NSMenu 列宽对齐与去重工具测试

    @Test("5 套菜单栏图标样式（门 / 吞吐舱 / 露珠 / 圆点 / 箭头）统一 16×16 模板画布且保留无障碍描述")
    func allIconStylesRenderUniformTemplateImages() {
        for style in IconStyle.allCases {
            #expect(!style.title.isEmpty)
            for isOpen in [false, true] {
                let label = isOpen ? "Hide" : "Show"
                let image = style.image(isOpen: isOpen, label: label)
                #expect(image.isTemplate == true)
                #expect(image.accessibilityDescription == label)
                #expect(image.size == NSSize(width: 16, height: 16))
            }
        }
    }

    @Test("macOS 27 NSMenu 图标可见性与列宽对齐：任意样式处于勾选态时图标绝不隐身、菜单总宽严格恒定")
    @MainActor
    func iconStyleSubmenuShowsAllIconsAndAlignsUniformly() {
        var widths: Set<CGFloat> = []
        for active in IconStyle.allCases {
            let submenu = Controller.makeIconStyleSubmenu(active: active, target: nil, action: nil)
            #expect(submenu.items.count == IconStyle.allCases.count)
            widths.insert(submenu.size.width)
            // 逐项单行验证：即使单独处于 .on 勾选态，也必须分配勾选列 + 16pt 图标列（无图标时仅约 81pt，带图标 >= 100pt）
            let single = NSMenu()
            let item = single.addItem(withTitle: "AAAA", action: nil, keyEquivalent: "")
            item.image = active.image(isOpen: false, label: active.title)
            if #available(macOS 27.0, *) {
                item.preferredImageVisibility = .visible
            }
            item.state = .on
            #expect(single.size.width >= 100)
        }
        #expect(widths.count == 1)
    }

    @Test("unique 保持首次出现顺序并去重")
    func uniquePreservesOrder() {
        #expect(Controller.unique(["a", "b", "a", "c", "b", "d"]) == ["a", "b", "c", "d"])
        #expect(Controller.unique([]) == [])
    }

    @Test("原生 Liquid Glass 图标包（AppIcon.icon）与 Info.plist 图标配置完整性")
    func nativeLiquidGlassIconBundleIntegrity() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let iconDir = repoRoot.appendingPathComponent("Resources/AppIcon.icon")
        let iconJSONData = try Data(contentsOf: iconDir.appendingPathComponent("icon.json"))
        let json = try #require(JSONSerialization.jsonObject(with: iconJSONData) as? [String: Any])
        let groups = try #require(json["groups"] as? [[String: Any]])
        #expect(groups.count == 3)
        for group in groups {
            let layers = try #require(group["layers"] as? [[String: Any]])
            for layer in layers {
                let imageName = try #require(layer["image-name"] as? String)
                let svgURL = iconDir.appendingPathComponent("Assets").appendingPathComponent(imageName)
                let svg = try String(contentsOf: svgURL, encoding: .utf8)
                #expect(svg.contains("<svg"))
                #expect(!svg.contains("<text"))
            }
        }

        let plistURL = repoRoot.appendingPathComponent("Resources/Info.plist")
        let plist = try #require(NSDictionary(contentsOf: plistURL) as? [String: Any])
        #expect(plist["CFBundleIconFile"] as? String == "AppIcon")
        #expect(plist["CFBundleIconName"] as? String == "AppIcon")
    }

    @Test("全屏与自动隐藏菜单栏防误缩测试：菜单栏收起、上滑退场或达最小保护宽度时绝不把首项缩成诱发 « 的极窄条")
    func shouldShrinkLeadFillerPreventsFullscreenFalsePositive() {
        // 1. 全屏菜单栏收起在屏幕外（门与补位项均不可见且门不在屏内）：绝不能减半
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 4, leadLength: 350, innerScale: 1,
            doorVisible: false, doorOnScreen: false, leadVisible: false,
            menuBarMayHide: true, pointerRevealedMenuBar: false
        ) == false)

        // 2. 全屏菜单栏刚离开光标正在上滑收起（补位项比门早一帧失去 .visible）：光标未驻留展开菜单栏，绝不能减半
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 4, leadLength: 350, innerScale: 1,
            doorVisible: true, doorOnScreen: true, leadVisible: false,
            menuBarMayHide: true, pointerRevealedMenuBar: false
        ) == false)

        // 3. 门窗口位置已滑出屏幕可见菜单栏带（如正在全屏退场动画中）：绝不能减半
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 4, leadLength: 350, innerScale: 1,
            doorVisible: true, doorOnScreen: false, leadVisible: false,
            menuBarMayHide: true, pointerRevealedMenuBar: true
        ) == false)

        // 4. 全屏下光标已驻留展开菜单栏，且超长应用菜单确实挤掉了首项：允许减半消除 «
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 4, leadLength: 350, innerScale: 1,
            doorVisible: true, doorOnScreen: true, leadVisible: false,
            menuBarMayHide: true, pointerRevealedMenuBar: true
        ) == true)

        // 5. 普通桌面（常驻菜单栏）切到超长菜单应用挤掉首项（哪怕光标不在菜单栏）：允许减半消除 «
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 4, leadLength: 350, innerScale: 1,
            doorVisible: true, doorOnScreen: true, leadVisible: false,
            menuBarMayHide: false, pointerRevealedMenuBar: false
        ) == true)

        // 6. 最小宽度与缩放下限守卫：46pt 不再减半成 23/11/5pt；1/16 下限触底不再继续缩
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 4, leadLength: 46, innerScale: 1.0 / 8,
            doorVisible: true, doorOnScreen: true, leadVisible: false,
            menuBarMayHide: false, pointerRevealedMenuBar: false
        ) == false)
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 4, leadLength: 100, innerScale: 1.0 / 16,
            doorVisible: true, doorOnScreen: true, leadVisible: false,
            menuBarMayHide: false, pointerRevealedMenuBar: false
        ) == false)

        // 7. 边界守卫：未收起、单补位项、长度过小均不继续减半
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: false, chainCount: 4, leadLength: 350, innerScale: 1,
            doorVisible: true, doorOnScreen: true, leadVisible: false,
            menuBarMayHide: false, pointerRevealedMenuBar: false
        ) == false)
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 1, leadLength: 950, innerScale: 1,
            doorVisible: true, doorOnScreen: true, leadVisible: false,
            menuBarMayHide: false, pointerRevealedMenuBar: false
        ) == false)
        #expect(Controller.shouldShrinkLeadFiller(
            isHidden: true, chainCount: 4, leadLength: 8, innerScale: 1,
            doorVisible: true, doorOnScreen: true, leadVisible: false,
            menuBarMayHide: false, pointerRevealedMenuBar: false
        ) == false)
    }

    @Test("菜单栏坐标在屏检测：正常落座返回 true，全屏/自动隐藏上滑出屏外返回 false")
    func isBarFrameOnScreenDetectsRetractedMenuBar() {
        let screen = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        // 正常落座在顶栏：minY = 1050, maxY = 1080
        #expect(Controller.isBarFrameOnScreen(
            doorFrame: NSRect(x: 1324, y: 1050, width: 24, height: 30),
            screenFrame: screen, menuBarHeight: 30
        ) == true)
        // 全屏菜单栏收起在顶边外（CG y = -30 对应 Cocoa minY = 1080, maxY = 1110）
        #expect(Controller.isBarFrameOnScreen(
            doorFrame: NSRect(x: 1324, y: 1080, width: 24, height: 30),
            screenFrame: screen, menuBarHeight: 30
        ) == false)
        // 空矩形
        #expect(Controller.isBarFrameOnScreen(
            doorFrame: .zero, screenFrame: screen, menuBarHeight: 30
        ) == false)
    }

    @Test("全屏切换恢复 innerScale：screen == nil 时保持自动隐藏状态，切回常驻菜单栏必触发复位")
    func resolveAutoHiddenTransitionPreservesFullscreenAndResetsOnExit() {
        // 1. 在全屏下缩过 innerScale，菜单栏收起后 window.screen 变 nil：绝不能误覆盖为 false
        let retracted = Controller.resolveAutoHiddenTransition(
            wasAutoHidden: true, screenMayHide: nil, innerScale: 0.25
        )
        #expect(retracted.isAutoHidden == true)
        #expect(retracted.shouldResetScale == false)

        // 2. 随后同应用退出全屏回到常驻菜单栏桌面（screenMayHide == false）：必须触发重置 innerScale
        let restored = Controller.resolveAutoHiddenTransition(
            wasAutoHidden: retracted.isAutoHidden, screenMayHide: false, innerScale: 0.25
        )
        #expect(restored.isAutoHidden == false)
        #expect(restored.shouldResetScale == true)

        // 3. 普通桌面间切换（原本就是 false）无需重复重置
        let normal = Controller.resolveAutoHiddenTransition(
            wasAutoHidden: false, screenMayHide: false, innerScale: 1
        )
        #expect(normal.isAutoHidden == false)
        #expect(normal.shouldResetScale == false)
    }

    @Test("非用户 ⌘ 整理收起时若瞬态帧只见部分补位项，保留完好的 4 项 lastChain")
    func resolvedChainForHidePreservesFullChainDuringTransientHide() {
        let prev = (indices: [0, 1, 2, 3], span: CGFloat(4), gap: CGFloat(0))
        let partialAnalysis = LayoutAnalysis(indices: [0], span: 1, gap: 0, chainCount: 1, issue: .splitFillers)

        // 非 ⌘ 整理期间遇瞬态缺项：沿用完整 4 项链
        let preserved = Controller.resolvedChainForHide(
            analysis: partialAnalysis, previousChain: prev, needsArrangeCheck: false
        )
        #expect(preserved.indices == [0, 1, 2, 3])
        #expect(preserved.span == 4)

        // 用户确实做过 ⌘ 整理：必须采用新测结果，才能提示拆散并修复
        let arranged = Controller.resolvedChainForHide(
            analysis: partialAnalysis, previousChain: prev, needsArrangeCheck: true
        )
        #expect(arranged.indices == [0])
        #expect(arranged.span == 1)
    }

    @Test("补位项必须保持零内容（image == nil 且 title 为空），绝不触发 macOS 27 MenuBarAgent 的 « 溢出按钮")
    func fillerButtonRemainsContentlessForMenuBarAgent() throws {
        let dewSourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Dew/Dew.swift")
        let source = try String(contentsOf: dewSourceURL, encoding: .utf8)
        // 确保任何地方都不会对 filler.button 赋 image，防止 MenuBarAgent 将透明补位项计入溢出图标并常驻显示 «
        #expect(!source.contains("filler.button?.image ="))
    }
}
