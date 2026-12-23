import CoolapkKit
import SwiftUI
import UIKit

public struct RootTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var appZoomNamespace
    @State private var startupRelease: AppReleaseInfo?
    @State private var showStartupUpdateAlert = false
    @State private var didRunStartupUpdateCheck = false
    @State private var layoutForm: C001LayoutForm = .compact
    @State private var trailingSafeInset: CGFloat = 0
    @State private var topSafeInset: CGFloat = 0
    @State private var containerTopInset: CGFloat = 0 // build55 iPad top rule, measured at tab roots
    @State private var readableContentWidth: CGFloat = 0 // build55 iPad landscape system readable width
    @State private var probeLastMeasure = "-" // build60-probe last measurer report
    @State private var usableWidth: CGFloat = 0
    /// Last root geometry seen, incl. while inactive (build38).
    @State private var lastRootGeometry: RootGeometry?
    @State private var probeBannerWidths = C001BannerProbeWidths()
    @State private var probePartition = C001PartitionProbe()
    @State private var probeFeedSize: CGSize = .zero
    @State private var probeDeckWidths = C001BannerProbeWidths()
    @State private var probeReplyDeck = C001ReplyDeckProbe()
    @State private var probePager = C001PagerProbe()
    @State private var probeExportURL: URL?
    @State private var showProbeExport = false
    /// Debug probe (build28-probe). Set false for formal builds; code retained.
    private static let probeEnabled = true // build78 probe: replies/coolpic floating capsule unify

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let visibleTabs = displayTabs

        ZStack {
            // Full-window page background: per-page backgrounds are sized to
            // the tab content frame (inside nav/tab safe areas) and left
            // black bars below the floating tab bar on inner portrait
            // (win 835 = 951-82-34, feed 736 = 835-nav-strip: layout was
            // full, only the background did not reach the screen edges).
            // Match C001PageBackgroundModifier exactly (incl. OLED pure
            // black): page backgrounds are sized to the tab content frame,
            // so any top/bottom/side band outside it shows this layer.
            // A different color here reads as a black/color-difference bar
            // at the screen edges in all three forms.
            ((colorScheme == .dark && appState.settings.useOledPureBlackDarkMode)
                ? Color.black
                : Color(.systemGroupedBackground))
                .ignoresSafeArea()
            TabView(selection: tabSelectionBinding) {
                ForEach(visibleTabs, id: \.rawValue) { tab in
                    // Plain joined tabs only (build41 user定版):
                    // the independent-search separation option is
                    // deleted outright -- no .search role, no
                    // floating publish button, no separation state.
                    Tab(
                        tab.title,
                        systemImage: tab.systemImage,
                        value: tab
                    ) {
                        tabNavigationStack(for: tab, state: $state)
                    }
                }
            }
            .modifier(C001RootTabViewStyleModifier()) // build55: iPad sidebarAdaptable (toolbar buttons share the top tab bar row), Duo/iPhone tabBarOnly
            .tabBarMinimizeBehavior(UIDevice.current.userInterfaceIdiom == .pad ? .never : (appState.settings.autoMinimizeTabBarOnScroll ? .onScrollDown : .never)) // build60-probe: minimize may keep iPad nav bar on its own row
            .ignoresSafeArea(state.composeMode != nil ? .keyboard : [], edges: .bottom)
            .environment(\.zoomNamespace, appZoomNamespace)
            .environment(\.c001ZoomTransitionEnabled, appState.settings.enableZoomTransition)
            .environment(\.oledPureBlack, appState.settings.useOledPureBlackDarkMode)
            .onChange(of: appState.settings.rootTabConfig) { _, _ in
                if !displayTabs.contains(appState.selectedTab) {
                    appState.selectedTab = displayTabs.first ?? .home
                }
            }
            .sheet(isPresented: $state.showOnboarding) {
                OnboardingView()
                    .interactiveDismissDisabled()
            }
            .sheet(isPresented: $state.showLoginSheet) {
                LoginSheet()
            }
            .sheet(isPresented: $state.showWebLoginSheet) {
                WebLoginSheet()
            }
            .sheet(item: $state.favoritePickerFeed) { feed in
                CollectionPickerSheet(feed: feed)
            }
            .sheet(item: $state.activeCaptchaRequest) { request in
                CaptchaWebViewSheet(challenge: request.challenge) { token in
                    appState.completeCaptcha(validateToken: token)
                }
            }
            .fullScreenCover(item: $state.mediaViewer) { presentation in
                MediaViewerView(presentation: presentation)
                    .environment(\.zoomNamespace, appZoomNamespace)
                    .environment(\.c001ZoomTransitionEnabled, appState.settings.enableZoomTransition)
            }

            .onChange(of: appState.mediaViewer != nil || appState.videoPlayer != nil) { _, allowsLandscape in
                OrientationLock.allowsLandscapeOnOuterScreen = allowsLandscape
            }
            .fullScreenCover(item: $state.videoPlayer) { presentation in
                NativeVideoPlayerSheet(presentation: presentation)
                    .environment(\.c001ZoomTransitionEnabled, appState.settings.enableZoomTransition)
                    .applyZoomTransition(sourceID: presentation.sourceID, in: appZoomNamespace)
            }

            ComposeFloatingOverlayHost(composeMode: $state.composeMode)
        }
        .environment(\.c001LayoutForm, layoutForm)
        .environment(\.c001TrailingSafeInset, trailingSafeInset)
        .environment(\.c001TopSafeInset, topSafeInset)
        .environment(\.c001ContainerTopInset, containerTopInset)
        .environment(\.c001UsableWidth, usableWidth)
        .environment(\.c001ReadableWidth, readableContentWidth)
        .onGeometryChange(for: RootGeometry.self) { geo in
            // Root frame is already laid out inside the safe area (probe:
            // win 382 on outer screen = 466 window - 84 rail). geo.size is
            // the usable width; subtracting safeAreaInsets again double-
            // deducted the rail (usable 298). Single truth: size = usable.
            RootGeometry(
                usableWidth: max(0, geo.size.width),
                trailingInset: geo.safeAreaInsets.trailing,
                topInset: geo.safeAreaInsets.top
            )
        } action: { _, rootGeo in
            // Transient geometry on background/foreground return can
            // report zero width or a dropped trailing inset while the
            // usable width is unchanged; accepting it flipped the
            // layout form and rebuilt the home pager (scroll position
            // lost, build35). Real form switches change usable width.
            guard rootGeo.usableWidth > 0 else { return }
            lastRootGeometry = rootGeo
            // Ignore geometry while backgrounded/inactive (build37):
            // transient sizes there flipped the form and rebuilt
            // pagers, flashing on foreground return. But never
            // ignore the first geometry (build38): at cold launch
            // scenePhase is still inactive when it fires and the
            // size does not change again on becoming active, so
            // usableWidth stayed 0 -- home capsule collapsed to
            // its 120 floor, margins wrong, deck width caps open
            // (card enlargement regression); folding back fired a
            // geometry change and everything looked normal again.
            guard scenePhase == .active || usableWidth == 0 else { return }
            let widthChanged = abs(rootGeo.usableWidth - usableWidth) > 0.5
            let form = C001LayoutForm(usableWidth: rootGeo.usableWidth)
            let applyGeometry = {
                if form != layoutForm {
                    layoutForm = form
                }
                if abs(rootGeo.trailingInset - trailingSafeInset) > 0.5,
                   widthChanged || rootGeo.trailingInset > 0 || trailingSafeInset < 60 {
                    trailingSafeInset = rootGeo.trailingInset
                }
                if abs(rootGeo.topInset - topSafeInset) > 0.5,
                   widthChanged || rootGeo.topInset > 0 || topSafeInset < 60 {
                    topSafeInset = rootGeo.topInset
                }
                if widthChanged {
                    usableWidth = rootGeo.usableWidth
                }
            }
            // No form-switch animation (build41 user定版): the
            // build37 0.35s morph animated the old form's
            // usableWidth/layoutForm inside the already-resized
            // window, so after backgrounding in one form and
            // returning in another the first frames rendered the
            // old (larger) width full-screen and shrank inward
            // to the settled column -- a layout that never
            // existed at either settled form. Geometry truth
            // must match the real window every frame: apply the
            // settled geometry directly, no transition.
            applyGeometry()
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-apply the last geometry on becoming active
            // (build38): geometry ignored while inactive may
            // never re-fire at the same size.
            guard phase == .active, let rootGeo = lastRootGeometry,
                  abs(rootGeo.usableWidth - usableWidth) > 0.5 else { return }
            let form = C001LayoutForm(usableWidth: rootGeo.usableWidth)
            if form != layoutForm { layoutForm = form }
            trailingSafeInset = rootGeo.trailingInset
            topSafeInset = rootGeo.topInset
            usableWidth = rootGeo.usableWidth
        }
        // Probe state guards (build21): assigning @State on every
        // preference delivery re-rendered the whole TabView per scroll
        // frame. Only real changes may touch root state.
        .onPreferenceChange(C001FeedWidthPreferenceKey.self) { size in
            if size.width > 0, size != probeFeedSize { probeFeedSize = size }
        }
        .onPreferenceChange(C001BannerWidthPreferenceKey.self) { widths in
            if widths != probeBannerWidths { probeBannerWidths = widths }
        }
        .onPreferenceChange(C001PartitionProbePreferenceKey.self) { probe in
            if probe != probePartition { probePartition = probe }
        }
        .onPreferenceChange(C001DeckWidthPreferenceKey.self) { widths in
            if widths != probeDeckWidths { probeDeckWidths = widths }
        }
        .onPreferenceChange(C001ReplyDeckProbePreferenceKey.self) { probe in
            if probe != probeReplyDeck { probeReplyDeck = probe }
        }
        .onPreferenceChange(C001PagerPreferenceKey.self) { pager in
            // offsetX moves every paging frame; probe only needs page/index.
            if pager.index != probePager.index || pager.pageWidth != probePager.pageWidth {
                probePager = pager
            }
        }
        .overlay {
            if Self.probeEnabled {
                GeometryReader { geo in
                    VStack(spacing: 2) {
                        Group {
                        Text("build79-probe idiom=\(UIDevice.current.userInterfaceIdiom == .pad ? "pad" : "phone") tab=\(appState.selectedTab.rawValue) cTop=\(Int(containerTopInset)) readable=\(Int(readableContentWidth)) static=\(Int(C001LayoutForm.measuredReadableWidth)) capsuleTop=\(Int(C001LayoutForm.topCapsuleTop(topSafeInset: topSafeInset, containerTopInset: containerTopInset))) opening=\(Int(C001LayoutForm.topContentOpening(topSafeInset: topSafeInset, containerTopInset: containerTopInset, hasSecondRow: true)))")
                        Text("measure \(probeLastMeasure) glassY=\(fmt(C001ProbeStore.shared.capsule.glass.minY)) glassH=\(fmt(C001ProbeStore.shared.capsule.glass.height))")
                        Text("build51-probe \(trailingSafeInset >= 60 && layoutForm == .compact ? "外屏" : layoutForm == .wide ? "内屏横" : "内屏竖/其他")")
                        Text("win \(Int(geo.size.width))x\(Int(geo.size.height)) fullH \(Int(geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)) form \(layoutForm.rawValue) strip=row")
                        Text("safe T\(Int(geo.safeAreaInsets.top)) R\(Int(geo.safeAreaInsets.trailing)) B\(Int(geo.safeAreaInsets.bottom)) feed \(Int(probeFeedSize.width))x\(Int(probeFeedSize.height))")
                        Text("usable \(Int(usableWidth)) col \(Int(min(usableWidth, C001LayoutForm.columnWidth(usableWidth: usableWidth)))) banner avail \(Int(probeBannerWidths.available)) eff \(Int(probeBannerWidths.effective))")
                        Text("card \(Int(usableWidth - C001LayoutForm.contentLeadingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset) - C001LayoutForm.contentTrailingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset))) partition grid \(Int(probePartition.gridWidth)) eff \(Int(probePartition.effectiveWidth)) wallH \(Int(probePartition.wallHeight))/availH \(Int(probePartition.availableHeight))")
                        Text("deck avail \(Int(probeDeckWidths.available)) eff \(Int(probeDeckWidths.effective)) pager off \(Int(probePager.offsetX)) page \(Int(probePager.pageWidth)) idx \(probePager.index)")
                        Text("replyDeck imgs \(probeReplyDeck.imageCount) container \(fmt(probeReplyDeck.containerWidth)) cap \(fmt(probeReplyDeck.widthCap)) avail \(fmt(probeReplyDeck.available)) eff \(fmt(probeReplyDeck.effective))")
                        Text("replyCard w \(fmt(probeReplyDeck.cardWidth)) media \(probeReplyDeck.cardMediaCount) expectCard \(fmt(usableWidth - C001LayoutForm.contentLeadingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset) - C001LayoutForm.contentTrailingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset)))")
                        Text("capsule glass L\(fmt(C001ProbeStore.shared.capsule.glass.minX)) R\(fmt(C001ProbeStore.shared.capsule.glass.maxX)) card L\(fmt(C001ProbeStore.shared.capsule.card.minX)) R\(fmt(C001ProbeStore.shared.capsule.card.maxX)) dL\(fmt(C001ProbeStore.shared.capsule.glass.minX - C001ProbeStore.shared.capsule.card.minX)) dR\(fmt(C001ProbeStore.shared.capsule.glass.maxX - C001ProbeStore.shared.capsule.card.maxX))")
                        }
                        .allowsHitTesting(false)
                        Button("导出探针") {
                            probeExportURL = writeCapsuleProbeFile(geo: geo)
                            showProbeExport = probeExportURL != nil
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.yellow)
                    }
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.55), in: .rect(cornerRadius: 8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
        }
        .sheet(isPresented: $showProbeExport) {
            VStack(spacing: 16) {
                Text("探针文件").font(.headline)
                Text(probeExportURL?.lastPathComponent ?? "").font(.footnote).foregroundStyle(.secondary)
                if let probeExportURL {
                    ShareLink(item: probeExportURL) {
                        Label("分享导出", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .presentationDetents([.height(220)])
        }
        // No floating back-to-top button (build35定版): tapping the
        // top (system status bar) returns to top via scrollsToTop on
        // the active feed (ActiveContentScrollViewBinder).
        .overlay(alignment: .bottom) {
            if let toast = appState.toastMessage {
                Text(toast)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: appState.toastMessage)
        .alert("发现新版本 \(startupRelease?.tagName ?? "")", isPresented: $showStartupUpdateAlert) {
            if let directURL = startupRelease?.downloadURL ?? startupRelease?.htmlURL {
                Button("直接下载") {
                    UIApplication.shared.open(directURL)
                }
            }
            if let url = startupRelease?.htmlURL {
                Button("前往 GitHub 查看") {
                    UIApplication.shared.open(url)
                }
            }
            Button("暂不更新", role: .cancel) {}
        } message: {
            Text(startupRelease?.name ?? "")
        }
        .task(id: "\(appState.showOnboarding)|\(appState.settings.onboardingCompleted)") {
            guard !appState.showOnboarding,
                  appState.settings.onboardingCompleted,
                  !didRunStartupUpdateCheck else { return }
            didRunStartupUpdateCheck = true
            guard appState.settings.autoCheckUpdate else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !appState.showOnboarding else { return }
            if let release = try? await UpdateChecker.fetchLatestRelease(),
               UpdateChecker.isNewerThanCurrent(release.tagName) {
                startupRelease = release
                showStartupUpdateAlert = true
            }
        }
    }

    private func fmt(_ value: CGFloat) -> String {
        String(format: "%.1f", value)
    }


    /// build59 deep probe: dump the real UIKit hierarchy so we can
    /// see why the iPad tab bar and navigation bar do not merge
    /// into one row (cTop stuck at 150 = two rows). Frames are in
    /// window coordinates.
    private static func hierarchyProbeLines() -> [String] {
        func f(_ r: CGRect) -> String {
            String(format: "x=%.1f y=%.1f w=%.1f h=%.1f", r.minX, r.minY, r.width, r.height)
        }
        func ins(_ i: UIEdgeInsets) -> String {
            String(format: "T%.1f L%.1f B%.1f R%.1f", i.top, i.left, i.bottom, i.right)
        }
        guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first
        else { return ["hierarchy: no window"] }
        var lines = ["--- hierarchy build59 ---",
                     "window \(f(window.bounds)) safe \(ins(window.safeAreaInsets)) idiom \(window.traitCollection.userInterfaceIdiom.rawValue) hSizeClass \(window.traitCollection.horizontalSizeClass.rawValue)"]
        // View-controller chain
        func vcLine(_ vc: UIViewController, _ depth: Int) {
            var extra = ""
            if let tab = vc as? UITabBarController {
                extra = " selectedIndex=\(tab.selectedIndex) tabBarHidden=\(tab.isTabBarHidden) tabBarFrame=\(f(tab.tabBar.convert(tab.tabBar.bounds, to: nil))) items=\(tab.tabBar.items?.count ?? -1)"
            }
            if let nav = vc as? UINavigationController {
                let bar = nav.navigationBar
                extra = " navBarHidden=\(nav.isNavigationBarHidden) toolbarHidden=\(nav.isToolbarHidden) navBarFrame=\(f(bar.convert(bar.bounds, to: nil))) navBarHiddenFlag=\(bar.isHidden) alpha=\(bar.alpha) translucent=\(bar.isTranslucent) largeTitles=\(bar.prefersLargeTitles) topTitle=\(bar.topItem?.title ?? "nil") leftItems=\(bar.topItem?.leftBarButtonItems?.count ?? -1) rightItems=\(bar.topItem?.rightBarButtonItems?.count ?? -1) backItem=\(bar.backItem?.title ?? "nil")"
            }
            lines.append(String(repeating: "  ", count: depth) + "VC \(type(of: vc)) view=\(f(vc.view.convert(vc.view.bounds, to: nil))) safe=\(ins(vc.view.safeAreaInsets))\(extra)")
            for child in vc.children { vcLine(child, depth + 1) }
            if let presented = vc.presentedViewController {
                lines.append(String(repeating: "  ", count: depth) + "presented:")
                vcLine(presented, depth + 1)
            }
        }
        if let root = window.rootViewController { vcLine(root, 0) }
        // Bar views anywhere in the window
        func walk(_ view: UIView, _ depth: Int) {
            let name = String(describing: type(of: view))
            if view is UITabBar || view is UINavigationBar || view is UIToolbar
                || name.contains("TabBar") || name.contains("NavigationBar") || name.contains("Toolbar") {
                var extra = ""
                if let bar = view as? UINavigationBar {
                    extra = " title=\(bar.topItem?.title ?? "nil") left=\(bar.topItem?.leftBarButtonItems?.count ?? -1) right=\(bar.topItem?.rightBarButtonItems?.count ?? -1) translucent=\(bar.isTranslucent) large=\(bar.prefersLargeTitles)"
                }
                if let bar = view as? UITabBar {
                    extra = " items=\(bar.items?.count ?? -1) selected=\(bar.selectedItem?.title ?? "nil") translucent=\(bar.isTranslucent)"
                }
                if let bar = view as? UIToolbar {
                    extra = " items=\(bar.items?.count ?? -1)"
                }
                var chain: [String] = []
                var sup = view.superview
                while let s = sup, chain.count < 6 {
                    chain.append(String(describing: type(of: s)))
                    sup = s.superview
                }
                lines.append("BAR \(name) frame=\(f(view.convert(view.bounds, to: nil))) hidden=\(view.isHidden) alpha=\(view.alpha) safe=\(ins(view.safeAreaInsets))\(extra) super=\(chain.joined(separator: "<"))")
                // direct subviews (buttons) frames
                for sub in view.subviews where sub.bounds.width > 0 && sub.bounds.height > 0 {
                    lines.append("  sub \(String(describing: type(of: sub))) frame=\(f(sub.convert(sub.bounds, to: nil))) hidden=\(sub.isHidden) alpha=\(sub.alpha)")
                }
            }
            for sub in view.subviews { walk(sub, depth + 1) }
        }
        walk(window, 0)
        return lines
    }

    /// Writes the capsule alignment probe to a shareable text file.
    /// Entry: probe overlay center-screen "导出胶囊探针" button (probe
    /// builds only; formal builds probeEnabled=false, code retained).
    private func writeCapsuleProbeFile(geo: GeometryProxy) -> URL? {
        let g = C001ProbeStore.shared.capsule.glass
        let f = C001ProbeStore.shared.capsule.firstCapsule
        let c = C001ProbeStore.shared.capsule.card
        func frame(_ r: CGRect) -> String {
            "x=\(fmt(r.minX)) y=\(fmt(r.minY)) w=\(fmt(r.width)) h=\(fmt(r.height)) left=\(fmt(r.minX)) right=\(fmt(r.maxX))"
        }
        let lines = [
            "都安 build79-probe 无胶囊首卡间距探针",
            "idiom: \(UIDevice.current.userInterfaceIdiom == .pad ? "pad" : "phone") tab: \(appState.selectedTab.rawValue) containerTopInset: \(fmt(containerTopInset)) readable: \(fmt(readableContentWidth)) staticReadable: \(fmt(C001LayoutForm.measuredReadableWidth))",
            "capsuleTop: \(fmt(C001LayoutForm.topCapsuleTop(topSafeInset: topSafeInset, containerTopInset: containerTopInset))) opening2row: \(fmt(C001LayoutForm.topContentOpening(topSafeInset: topSafeInset, containerTopInset: containerTopInset, hasSecondRow: true))) column: \(fmt(C001LayoutForm.columnWidth(usableWidth: usableWidth)))",
            "lastMeasure: \(probeLastMeasure)",
            "glassFrame: \(frame(C001ProbeStore.shared.capsule.glass))",
            "time: \(ISO8601DateFormatter().string(from: Date()))",
            "form: \(layoutForm.rawValue) usable: \(fmt(usableWidth)) trailingSafeInset: \(fmt(trailingSafeInset))",
            "window: \(fmt(geo.size.width))x\(fmt(geo.size.height)) safe T\(fmt(geo.safeAreaInsets.top)) R\(fmt(geo.safeAreaInsets.trailing)) B\(fmt(geo.safeAreaInsets.bottom))",
            "glass（玻璃底）: \(frame(g))",
            "firstCapsule（首胶囊，条横滚时随滚动移位）: \(frame(f))",
            "card（帖子卡列，只记 x/宽）: \(frame(c))",
            "diff glass.left-card.left: \(fmt(g.minX - c.minX))",
            "diff glass.right-card.right: \(fmt(g.maxX - c.maxX))",
            "diff firstCapsule.left-glass.left: \(fmt(f.minX - g.minX))",
            "diff glass.width-card.width: \(fmt(g.width - c.width))",
            "firstCard: \(frame(C001ProbeStore.shared.firstCard)) frostBlank: \(fmt(C001LayoutForm.topBlankFrostHeight(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingSafeInset))) frostCapsule: \(fmt(C001LayoutForm.topFrostHeight(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingSafeInset))) frostFrame: \(frame(C001ProbeStore.shared.frostFrame)) openingNoCapsule: \(fmt(C001LayoutForm.topContentMargin(topSafeInset: topSafeInset, containerTopInset: containerTopInset, usableWidth: usableWidth, trailingInset: trailingSafeInset)))",
            "searchField: x=\(fmt(C001ProbeStore.shared.searchField.minX)) y=\(fmt(C001ProbeStore.shared.searchField.minY)) w=\(fmt(C001ProbeStore.shared.searchField.width)) h=\(fmt(C001ProbeStore.shared.searchField.height)) right=\(fmt(C001ProbeStore.shared.searchField.maxX))",
            "glassUnder: safeAreaInset=none contentScrollsUnderGlass=true feedIgnoresTopSafeArea=true pageBg=\(colorScheme == .dark ? (appState.settings.useOledPureBlackDarkMode ? "oledBlack" : "systemGroupedBackground-dark") : "systemGroupedBackground-light") navBarBg=hidden scrollEdgeTop=soft",
            "replyDeck: imgs=\(probeReplyDeck.imageCount) container=\(fmt(probeReplyDeck.containerWidth)) cap=\(fmt(probeReplyDeck.widthCap)) avail=\(fmt(probeReplyDeck.available)) eff=\(fmt(probeReplyDeck.effective))",
            "replyCard: w=\(fmt(probeReplyDeck.cardWidth)) media=\(probeReplyDeck.cardMediaCount) expectCard=\(fmt(usableWidth - C001LayoutForm.contentLeadingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset) - C001LayoutForm.contentTrailingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset)))",
            "homePager: off=\(fmt(probePager.offsetX)) pageWidth=\(fmt(probePager.pageWidth)) index=\(probePager.index) expectOff=\(fmt(probePager.pageWidth * CGFloat(probePager.index)))",
            "note: 旋转/展开合上后导出；homePager.off 应等于 expectOff（对齐当前页），不等即错位。",
        ] + Self.hierarchyProbeLines()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("duan-build79-pager-probe.txt")
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Configured tabs (max 5), plain joined bar.
    private var displayTabs: [RootTab] {
        var tabs = appState.settings.rootTabConfig.visibleTabs
        // 隐藏发布按钮 (build37): remove the bottom 发布 tab too.
        if appState.settings.hideHomePublishButton {
            tabs.removeAll { $0 == .publish }
        }
        return tabs
    }

    /// Measures the capsule-overlay container origin (build55):
    /// a tab root view's frame top + its safe-area top = directly
    /// under the system top bar. On iPad that is under the top
    /// tab bar row (toolbar buttons share it, sidebarAdaptable);
    /// the central top rule derives capsule/content positions
    /// from this measured origin instead of the window status
    /// inset alone (build54 iPad capsule overlapped the banner).
    private func containerTopMeasurer(tab: RootTab) -> some View {
        C001TopMeasurerView { containerTop, readableWidth, boundsWidth, windowWidth, safeTop in
            probeLastMeasure = "\(tab.rawValue) sel=\(appState.selectedTab == tab) bounds=\(Int(boundsWidth)) win=\(Int(windowWidth)) readable=\(Int(readableWidth)) cTop=\(Int(containerTop)) safeTop=\(Int(safeTop))"
            // build56: hidden tabs / narrow-column roots must not
            // overwrite the truths (width narrowed on tab switch).
            guard appState.selectedTab == tab else { return }
            if containerTop > 0, abs(containerTop - containerTopInset) > 0.5 {
                containerTopInset = containerTop
            }
            if readableWidth > 0, boundsWidth >= windowWidth - 1, windowWidth > 1050, abs(readableWidth - readableContentWidth) > 0.5 { // build56: full-window landscape only
                readableContentWidth = readableWidth
                C001LayoutForm.measuredReadableWidth = readableWidth
            }
        }
        .allowsHitTesting(false)
    }

    private func tabNavigationStack(for tab: RootTab, state: Bindable<AppState>) -> some View {
        Group {
            switch tab {
            case .home:
                NavigationStack(path: state.homeNavigationPath) {
                    HomeView()
                        .background { containerTopMeasurer(tab: tab) }
                        .c001NativeTopBar(frost: false) // frost inside, below capsule (build28)
                        .navigationDestination(for: AppRoute.self, destination: destinationView)
                }
            case .publish:
                // Action tab: selection is intercepted in tabSelectionBinding and
                // never actually switches here; this is only a safe placeholder.
                Color.clear
            case .partition:
                NavigationStack(path: state.partitionNavigationPath) {
                    PartitionHubView()
                        .background { containerTopMeasurer(tab: tab) }
                        .c001NativeTopBar()
                        .navigationDestination(for: AppRoute.self, destination: destinationView)
                }
            case .follow:
                NavigationStack(path: state.followNavigationPath) {
                    FollowView(showsBackButton: false)
                        .background { containerTopMeasurer(tab: tab) }
                        .c001NativeTopBar(frost: false) // own frost below floating strip (build47)
                        .navigationDestination(for: AppRoute.self, destination: destinationView)
                }
            case .swipe:
                NavigationStack(path: state.swipeNavigationPath) {
                    // Discover deck is fullscreen (build36 user定版):
                    // no readable column width wrapper.
                    SwipeDeckView()
                        .background { containerTopMeasurer(tab: tab) }
                        .c001NativeTopBar()
                        .navigationDestination(for: AppRoute.self, destination: destinationView)
                }
            case .profile:
                NavigationStack(path: state.profileNavigationPath) {
                    ProfileTabView()
                        .background { containerTopMeasurer(tab: tab) }
                        .c001NativeTopBar()
                        .navigationDestination(for: AppRoute.self, destination: destinationView)
                }
            case .search:
                NavigationStack(path: state.searchNavigationPath) {
                    SearchView(isRootTab: true)
                        .background { containerTopMeasurer(tab: tab) }
                        .c001NativeTopBar(frost: false) // frost inside, below search field (build28)
                        .navigationDestination(for: AppRoute.self, destination: destinationView)
                }
            }
        }
        .measureToolbarContainerWidth()
        .background {
            RootTabBarVisibilityReconciler(
                isSelectedTab: appState.selectedTab == tab,
                shouldHideTabBar: appState.activeTopRoute?.requiresHiddenTabBar == true,
                hasHiddenSeed: appState.hiddenTabBarSeed != nil,
                pathCount: navigationPathCount(for: tab),
                onClearTabSeed: {
                    appState.clearTabBarHiddenForTab(tab)
                }
            )
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        }
    }

    private func navigationPathCount(for tab: RootTab) -> Int {
        switch tab {
        case .home: appState.homeNavigationPath.count
        case .partition: appState.partitionNavigationPath.count
        case .publish: 0
        case .follow: appState.followNavigationPath.count
        case .swipe: appState.swipeNavigationPath.count
        case .profile: appState.profileNavigationPath.count
        case .search: appState.searchNavigationPath.count
        }
    }

    private var tabSelectionBinding: Binding<RootTab> {
        Binding(
            get: { appState.selectedTab },
            set: { newTab in
                if newTab == .publish {
                    if appState.accounts.isLoggedIn {
                        appState.composeMode = .newFeed
                    } else {
                        appState.showLoginSheet = true
                    }
                    return
                }
                if newTab == appState.selectedTab {
                    appState.clearTabBarHiddenForTab(newTab)
                    switch newTab {
                    case .home:
                        if !appState.homeNavigationPath.isEmpty {
                            appState.homeNavigationPath.removeAll()
                        } else {
                            appState.homeDoubleTapTrigger += 1
                        }
                    case .partition:
                        appState.partitionNavigationPath.removeAll()
                    case .publish:
                        break
                    case .follow:
                        if !appState.followNavigationPath.isEmpty {
                            appState.followNavigationPath.removeAll()
                        } else {
                            appState.followDoubleTapTrigger += 1
                        }
                    case .swipe:
                        if !appState.swipeNavigationPath.isEmpty {
                            appState.swipeNavigationPath.removeAll()
                        } else {
                            appState.swipeDoubleTapTrigger += 1
                        }
                    case .profile:
                        appState.profileNavigationPath.removeAll()
                    case .search:
                        appState.searchNavigationPath.removeAll()
                    }
                } else {
                    appState.selectedTab = newTab
                }
            }
        )
    }

    @ViewBuilder
    private func destinationView(for route: AppRoute) -> some View {
        AppRouteDestinationView(route: route, zoomNamespace: appZoomNamespace)
    }
}

public struct AppRouteDestinationView: View {
    public let route: AppRoute
    public let zoomNamespace: Namespace.ID?
    @Environment(AppState.self) private var appState
    @Environment(\.c001TrailingSafeInset) private var trailingSafeInset
    @Environment(\.c001TopSafeInset) private var topSafeInset
    @Environment(\.c001UsableWidth) private var usableWidth

    public init(route: AppRoute, zoomNamespace: Namespace.ID? = nil) {
        self.route = route
        self.zoomNamespace = zoomNamespace
    }

    public var body: some View {
        Group {
        switch route {
        case let .feed(id, initial, transitionID, scrollToComments):
            // Zoom on feed detail only when the user enables it
            // (build44 setting, default off): .navigationTransition
            // (.zoom) replaces the system edge-swipe pop with a
            // drag-to-shrink-to-source gesture -- pure right/down
            // swipes got stolen by scrolling and the image deck,
            // only a diagonal down-right drag returned reliably
            // (build42). Off = plain push, system global swipe-back
            // (left edge, rightward).
            FeedDetailView(feedID: id, initialFeed: initial, scrollToComments: scrollToComments)
                .c001NativeTopBar()
                .applyZoomTransition(
                    sourceID: appState.settings.enableZoomTransition ? transitionID : nil,
                    in: zoomNamespace
                )
        case let .user(uid, initialUsername, initialAvatar, transitionID, initialTab):
            UserDetailView(uid: uid, initialUsername: initialUsername, initialAvatar: initialAvatar, initialTab: initialTab)
                .c001NativeTopBar(frost: false) // frost inside, below strip (build28)
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .topic(tag, transitionID):
            TopicDetailView(tag: tag)
                .c001NativeTopBar(frost: false) // frost inside, below strip (build28)
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .product(id, initialTitle, transitionID):
            ProductDetailView(productID: id, initialTitle: initialTitle)
                .c001NativeTopBar(frost: false) // frost inside, below strip (build28)
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .app(id, initialTitle, transitionID):
            AppDetailView(appID: id, initialTitle: initialTitle)
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .collection(id, initialTitle, transitionID):
            CollectionDetailView(collectionID: id, initialTitle: initialTitle)
                .c001NativeTopBar(frost: false) // frost inside, below strip (build28)
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .album(id, initialTitle, transitionID):
            AlbumDetailView(albumID: id, initialTitle: initialTitle)
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .dyh(id, initialTitle, transitionID):
            DyhDetailView(dyhID: id, initialTitle: initialTitle)
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .event(id, initial, transitionID):
            EventDetailView(eventID: id, initialEvent: initial)
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .page(link, title, transitionID):
            PageFeedView(link: link, title: title)
                .c001NativeTopBar(frost: false) // frost inside, below strip (build28)
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .scopedSearch(context, _):
            ScopedSearchView(context: context)
                .c001NativeTopBar()
        case .partitionHub:
            PartitionHubView()
                .c001NativeTopBar()
        case let .followFeed(transitionID):
            FollowView(showsBackButton: true)
                .c001NativeTopBar(frost: false) // own frost below floating strip (build47)
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .productCategoryBrowser(initialCategory, transitionID):
            ProductCategoryBrowserView(initialCategory: initialCategory)
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .coolpic(tag, transitionID):
            CoolPicView(initialTag: tag)
                .c001NativeTopBar(frost: false) // build78: frost inside, below floating capsule
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case .search:
            SearchView()
                .c001NativeTopBar(frost: false) // frost inside, below search field (build28)
        case .messages:
            MessagesView()
                .c001NativeTopBar(frost: false) // frost inside, below capsule (build37)
        case let .chat(ukey, uid, username, avatar, transitionID):
            ChatThreadView(ukey: ukey, peerUID: uid, peerName: username, peerAvatar: avatar)
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .history(transitionID):
            HistoryListView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .favorites(transitionID):
            FavoritesListView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .localFollowList(transitionID):
            LocalFollowListView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .myRecentVisits(transitionID):
            UserRecentVisitsView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .myLikes(transitionID):
            UserLikesListView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .myReplies(transitionID):
            UserRepliesListView()
                .c001NativeTopBar(frost: false) // build78: frost inside, below floating capsule
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .accounts(transitionID):
            AccountsView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .settings(transitionID):
            SettingsView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .contentFilterSettings(transitionID):
            ContentFilterSettingsView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .blacklist(isTopic, transitionID):
            BlacklistView(isTopic: isTopic)
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .deviceIdentity(transitionID):
            DeviceIdentityView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .protocolParams(transitionID):
            ProtocolParamsView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .about(transitionID):
            AboutView()
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        case let .web(url, transitionID):
            InAppWebView(url: url)
                .c001NativeTopBar()
                .applyZoomTransition(sourceID: transitionID, in: zoomNamespace)
        }
        }
        // Settings family (build35): same total width / safe distance /
        // scrollbar as every other page — full-window scroll frame,
        // section edges on the card column (landscape 97/20 card 750,
        // outer 14/0 card 368, portrait 16/16 card 637), indicator at
        // the screen right edge. Previously capped in the readable
        // column with system 20 margins and an in-column scrollbar.
        .modifier(TabBarHiddenRouteModifier(shouldHide: route.requiresHiddenTabBar))
        .modifier(C001RailListExpansion(
            railInset: C001LayoutForm.railAvoidance(trailingInset: trailingSafeInset),
            enabled: route.isSettingsFamily
        ))
        // Messages and feed detail handle their own full-width scroll frame
        // + column centering; capping here shrank the frame and pulled
        // the scrollbar in from the screen edge.
        .c001ReadableWidth(route.handlesOwnScrollWidth || route.isSettingsFamily ? .infinity : nil)
    }
}

private extension AppRoute {
    var isSettingsFamily: Bool {
        switch self {
        case .accounts, .settings, .contentFilterSettings, .blacklist,
             .deviceIdentity, .protocolParams, .about:
            return true
        default:
            return false
        }
    }

    var handlesOwnScrollWidth: Bool {
        switch self {
        case .messages, .feed, .search,
             .user, .topic, .product, .app, .collection, .album, .dyh,
             .event, .page, .history, .favorites, .localFollowList,
             .myRecentVisits, .myLikes, .myReplies, .followFeed, .partitionHub:
            // Full-window scroll frame + home content pads inside each
            // view (750 landscape / 637 portrait card); the cap frame
            // fought the trailing
            // safe-area expansion and cards came out wider (build24).
            return true
        default:
            return false
        }
    }

    var requiresHiddenTabBar: Bool {
        // build61 iPad: every pushed page hides the top tab bar so
        // the system nav row (back + page buttons) sits on the top
        // row like detail/messages already did; root tabs keep the
        // tab bar and overlay their buttons onto its row (custom,
        // system merge never happened). Duo/iPhone unchanged.
        if UIDevice.current.userInterfaceIdiom == .pad { return true }
        switch self {
        case .messages, .chat, .web, .feed:
            return true
        default:
            return false
        }
    }
}

private struct TabBarHiddenRouteModifier: ViewModifier {
    // build62: applied centrally to every destination; gate keeps
    // Duo/iPhone behavior (only messages/chat/web/feed hide) while
    // iPad hides the top tab bar on every pushed page so the system
    // nav row (back + buttons) is the top row. build61 only flipped
    // requiresHiddenTabBar but the modifier was still attached to
    // just 4 routes, so secondary pages kept tab bar + nav row.
    let shouldHide: Bool
    @Environment(AppState.self) private var appState
    @State private var routeSeed = UUID().uuidString
    @State private var observedTab: RootTab?

    private var activeTopKeepsTabBarHidden: Bool {
        appState.activeTopRoute?.requiresHiddenTabBar == true
    }

    private var previousRouteKeepsTabBarHidden: Bool {
        appState.previousRouteBeforeTop?.requiresHiddenTabBar == true
    }

    func body(content: Content) -> some View {
        if shouldHide {
            content
                .background {
                    TabBarRouteLifecycleObserver(
                    shouldStayHiddenOnChildPush: {
                        activeTopKeepsTabBarHidden
                    },
                    shouldStayHiddenOnPop: {
                        previousRouteKeepsTabBarHidden
                    },
                    onWillAppear: { tabBarController, animated in
                        let tab = observedTab ?? appState.selectedTab
                        observedTab = tab
                        appState.setTabBarHidden(seed: routeSeed, tab: tab)
                        if let tabBarController, !tabBarController.isTabBarHidden {
                            tabBarController.setTabBarHidden(true, animated: animated)
                        }
                    },
                    onShouldReveal: { tabBarController, animated in
                        if !activeTopKeepsTabBarHidden {
                            appState.clearTabBarHiddenForTab(observedTab ?? appState.selectedTab)
                        }
                        appState.clearTabBarHidden(seed: routeSeed)
                        if appState.hiddenTabBarSeed == nil,
                           !activeTopKeepsTabBarHidden,
                           let tabBarController,
                           tabBarController.isTabBarHidden {
                            tabBarController.setTabBarHidden(false, animated: animated)
                        }
                    },
                    onRemovedFromStack: { tabBarController in
                        if !activeTopKeepsTabBarHidden {
                            appState.clearTabBarHiddenForTab(observedTab ?? appState.selectedTab)
                        }
                        appState.clearTabBarHidden(seed: routeSeed)
                        if appState.hiddenTabBarSeed == nil,
                           !activeTopKeepsTabBarHidden,
                           let tabBarController,
                           tabBarController.isTabBarHidden {
                            tabBarController.setTabBarHidden(false, animated: true)
                        }
                    }
                )
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            }
                .onAppear {
                    let tab = appState.selectedTab
                    observedTab = tab
                    appState.setTabBarHidden(seed: routeSeed, tab: tab)
                }
        } else {
            content
        }
    }
}

private struct TabBarRouteLifecycleObserver: UIViewControllerRepresentable {
    let shouldStayHiddenOnChildPush: @MainActor () -> Bool
    let shouldStayHiddenOnPop: @MainActor () -> Bool
    let onWillAppear: @MainActor (UITabBarController?, Bool) -> Void
    let onShouldReveal: @MainActor (UITabBarController?, Bool) -> Void
    let onRemovedFromStack: @MainActor (UITabBarController?) -> Void

    func makeUIViewController(context: Context) -> ObserverViewController {
        let controller = ObserverViewController()
        updateCallbacks(on: controller)
        return controller
    }

    func updateUIViewController(_ uiViewController: ObserverViewController, context: Context) {
        updateCallbacks(on: uiViewController)
    }

    static func dismantleUIViewController(_ uiViewController: ObserverViewController, coordinator: ()) {
        uiViewController.handleDismantle()
    }

    private func updateCallbacks(on controller: ObserverViewController) {
        controller.shouldStayHiddenOnChildPush = shouldStayHiddenOnChildPush
        controller.shouldStayHiddenOnPop = shouldStayHiddenOnPop
        controller.onWillAppear = onWillAppear
        controller.onShouldReveal = onShouldReveal
        controller.onRemovedFromStack = onRemovedFromStack
    }

    final class ObserverViewController: UIViewController {
        var shouldStayHiddenOnChildPush: (@MainActor () -> Bool)?
        var shouldStayHiddenOnPop: (@MainActor () -> Bool)?
        var onWillAppear: (@MainActor (UITabBarController?, Bool) -> Void)?
        var onShouldReveal: (@MainActor (UITabBarController?, Bool) -> Void)?
        var onRemovedFromStack: (@MainActor (UITabBarController?) -> Void)?

        private weak var cachedTabBarController: UITabBarController?
        private var lifecycleGeneration: UInt64 = 0

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        private func resolvedTabBarController() -> UITabBarController? {
            let found = (parent ?? self).tabBarController ?? tabBarController ?? cachedTabBarController
            if let found {
                cachedTabBarController = found
            }
            return found
        }

        private func isActiveInNavigationStack() -> Bool {
            let host = parent ?? self
            if host.isBeingDismissed || host.isMovingFromParent {
                return false
            }
            if let nav = host.navigationController {
                return nav.viewControllers.contains(host)
            }
            return false
        }

        func handleDismantle() {
            lifecycleGeneration &+= 1
            let tb = resolvedTabBarController()
            let removeAction = onRemovedFromStack
            if let tb, tb.isTabBarHidden, shouldStayHiddenOnPop?() != true, shouldStayHiddenOnChildPush?() != true {
                tb.setTabBarHidden(false, animated: true)
            }
            Task { @MainActor [weak tb] in
                removeAction?(tb)
            }
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            _ = resolvedTabBarController()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            lifecycleGeneration &+= 1
            let appearGen = lifecycleGeneration
            let tb = resolvedTabBarController()
            if let coordinator = transitionCoordinator, coordinator.isInteractive {
                // Interactive return back to this hidden-bar screen: commit hide cleanly once finger releases without cancelling.
                coordinator.notifyWhenInteractionChanges { [weak self, weak tb] context in
                    guard !context.isCancelled else { return }
                    Task { @MainActor [weak self, weak tb] in
                        guard let self,
                              self.lifecycleGeneration == appearGen,
                              self.isActiveInNavigationStack() else { return }
                        self.onWillAppear?(tb, true)
                    }
                }
            } else {
                onWillAppear?(tb, animated)
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            lifecycleGeneration &+= 1
            let host: UIViewController = parent ?? self
            let tb = resolvedTabBarController()
            let isPopping: Bool = {
                if host.isMovingFromParent || host.isBeingDismissed { return true }
                if let nav = host.navigationController {
                    return !nav.viewControllers.contains(host)
                }
                return true
            }()

            if !isPopping {
                // Child view pushed on top (e.g. Messages -> Chat stays hidden; Chat -> User reveals).
                if shouldStayHiddenOnChildPush?() == false {
                    onShouldReveal?(tb, animated)
                }
                return
            }

            if shouldStayHiddenOnPop?() == true {
                return
            }

            let revealAction = onShouldReveal
            let keepHiddenOnPop = shouldStayHiddenOnPop
            let stayHiddenOnPush = shouldStayHiddenOnChildPush

            func reconcileAfterTransition(delayNanoseconds: UInt64) {
                Task { @MainActor [weak tb] in
                    try? await Task.sleep(nanoseconds: delayNanoseconds)
                    guard keepHiddenOnPop?() != true, stayHiddenOnPush?() != true else { return }
                    revealAction?(tb, false)
                }
            }

            if let coordinator = transitionCoordinator, coordinator.isInteractive {
                // Interactive swipe-back: do NOT toggle tab bar mid-drag (avoids grey placeholder flash);
                // capture closures without `[weak self]` so rapid SwiftUI teardown cannot drop the reveal.
                coordinator.notifyWhenInteractionChanges { [weak tb] context in
                    guard !context.isCancelled else { return }
                    Task { @MainActor [weak tb] in
                        guard keepHiddenOnPop?() != true else { return }
                        revealAction?(tb, true)
                        reconcileAfterTransition(delayNanoseconds: 280_000_000)
                    }
                }
                coordinator.animate(alongsideTransition: nil) { [weak tb] context in
                    guard !context.isCancelled else { return }
                    Task { @MainActor [weak tb] in
                        guard keepHiddenOnPop?() != true else { return }
                        revealAction?(tb, false)
                    }
                }
            } else {
                revealAction?(tb, animated)
                if let coordinator = transitionCoordinator {
                    coordinator.animate(alongsideTransition: nil) { [weak tb] context in
                        guard !context.isCancelled else { return }
                        Task { @MainActor [weak tb] in
                            guard keepHiddenOnPop?() != true else { return }
                            revealAction?(tb, false)
                        }
                    }
                    reconcileAfterTransition(delayNanoseconds: 380_000_000)
                }
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            lifecycleGeneration &+= 1
            let host: UIViewController = parent ?? self
            let tb = resolvedTabBarController()
            let removed: Bool
            if host.isBeingDismissed || host.isMovingFromParent {
                removed = true
            } else if let nav = host.navigationController {
                removed = !nav.viewControllers.contains(host)
            } else {
                removed = (host.parent == nil && view.window == nil)
            }
            if removed {
                onRemovedFromStack?(tb)
            }
        }
    }
}

/// Reconciles `UITabBarController.isTabBarHidden` at the root of each tab stack so
/// interrupted zoom/push transitions can never leave a parent screen without its tab bar.
private struct RootTabBarVisibilityReconciler: UIViewControllerRepresentable {
    let isSelectedTab: Bool
    let shouldHideTabBar: Bool
    let hasHiddenSeed: Bool
    let pathCount: Int
    let onClearTabSeed: @MainActor () -> Void

    func makeUIViewController(context: Context) -> ReconcilerViewController {
        let controller = ReconcilerViewController()
        applyState(to: controller)
        return controller
    }

    func updateUIViewController(_ uiViewController: ReconcilerViewController, context: Context) {
        applyState(to: uiViewController)
        uiViewController.reconcileIfNeeded()
    }

    private func applyState(to controller: ReconcilerViewController) {
        controller.isSelectedTab = isSelectedTab
        controller.shouldHideTabBar = shouldHideTabBar
        controller.hasHiddenSeed = hasHiddenSeed
        controller.onClearTabSeed = onClearTabSeed
    }

    final class ReconcilerViewController: UIViewController {
        var isSelectedTab = false
        var shouldHideTabBar = false
        var hasHiddenSeed = false
        var onClearTabSeed: (@MainActor () -> Void)?

        private weak var cachedTabBarController: UITabBarController?
        private var reconcileTask: Task<Void, Never>?
        private var reconcileGeneration: UInt64 = 0

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            _ = resolvedTabBarController()
        }

        private func resolvedTabBarController() -> UITabBarController? {
            let found = (parent ?? self).tabBarController ?? tabBarController ?? cachedTabBarController
            if let found {
                cachedTabBarController = found
            }
            return found
        }

        private func resolvedNavigationController() -> UINavigationController? {
            if let direct = navigationController ?? parent?.navigationController {
                return direct
            }
            var queue: [UIViewController] = parent?.children ?? children
            while !queue.isEmpty {
                let candidate = queue.removeFirst()
                if let nav = candidate as? UINavigationController {
                    return nav
                }
                queue.append(contentsOf: candidate.children)
            }
            return nil
        }

        func reconcileIfNeeded() {
            guard isSelectedTab, !shouldHideTabBar else {
                reconcileGeneration &+= 1
                reconcileTask?.cancel()
                reconcileTask = nil
                return
            }

            guard let tb = resolvedTabBarController() else { return }
            let nav = resolvedNavigationController()
            let coordinator = nav?.transitionCoordinator

            guard tb.isTabBarHidden || hasHiddenSeed || coordinator != nil else {
                reconcileGeneration &+= 1
                reconcileTask?.cancel()
                reconcileTask = nil
                return
            }

            if let coordinator, coordinator.isInteractive {
                reconcileGeneration &+= 1
                let gen = reconcileGeneration
                coordinator.notifyWhenInteractionChanges { [weak self] context in
                    guard !context.isCancelled else { return }
                    Task { @MainActor [weak self] in
                        guard let self, self.reconcileGeneration == gen else { return }
                        self.revealAndScheduleConfirmation(animated: true)
                    }
                }
                return
            }

            let gen = revealAndScheduleConfirmation(animated: true)

            if let coordinator {
                coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.reconcileGeneration == gen else { return }
                        self.ensureTabBarVisibleNow(animated: false)
                    }
                }
            }
        }

        @discardableResult
        private func revealAndScheduleConfirmation(animated: Bool) -> UInt64 {
            reconcileGeneration &+= 1
            let gen = reconcileGeneration
            reconcileTask?.cancel()

            guard isSelectedTab, !shouldHideTabBar else { return gen }
            if let tb = resolvedTabBarController(), tb.isTabBarHidden {
                tb.setTabBarHidden(false, animated: animated)
            }

            reconcileTask = Task { @MainActor [weak self] in
                guard let self, self.reconcileGeneration == gen else { return }
                self.ensureTabBarVisibleNow(animated: animated)

                for delayNs in [180_000_000 as UInt64, 270_000_000 as UInt64] {
                    try? await Task.sleep(nanoseconds: delayNs)
                    guard !Task.isCancelled,
                          self.reconcileGeneration == gen,
                          self.isSelectedTab,
                          !self.shouldHideTabBar else { return }
                    self.ensureTabBarVisibleNow(animated: false)
                }
            }
            return gen
        }

        private func ensureTabBarVisibleNow(animated: Bool) {
            guard isSelectedTab, !shouldHideTabBar else { return }
            if hasHiddenSeed {
                onClearTabSeed?()
            }
            if let tb = resolvedTabBarController(), tb.isTabBarHidden {
                tb.setTabBarHidden(false, animated: animated)
            }
        }
    }
}
private struct RootGeometry: Equatable {
    let usableWidth: CGFloat
    let trailingInset: CGFloat
    let topInset: CGFloat
}


/// iPad top tab bar (build55): sidebarAdaptable puts the tab bar
/// at the top on iPad and the navigation toolbar buttons share
/// that row (avatar leading, search/envelope trailing, tabs
/// center). tabBarOnly gave the tab bar its own row with the
/// toolbar buttons on a second row below (user screenshots
/// 16:57). Duo / iPhone keep tabBarOnly exactly as before.
private struct C001RootTabViewStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            content.tabViewStyle(.tabBarOnly) // build60: user 18:03 sidebar off (affects back gesture); top floating tab bar retained, buttons custom overlay
        } else {
            content.tabViewStyle(.tabBarOnly)
        }
    }
}


/// Measures, at a tab root: (1) the capsule-overlay container
/// origin = frame top + safe-area top (directly under the
/// system top bar), (2) the system readableContentGuide width
/// (iPad landscape column truth, build55 user 17:08).
private struct C001TopMeasurerView: UIViewRepresentable {
    let onMeasure: @MainActor (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) -> Void

    func makeUIView(context: Context) -> MeasurerView {
        let view = MeasurerView()
        view.onMeasure = onMeasure
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: MeasurerView, context: Context) {
        uiView.onMeasure = onMeasure
        uiView.report()
    }

    final class MeasurerView: UIView {
        var onMeasure: (@MainActor (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) -> Void)?
        private var lastContainerTop: CGFloat = -1
        private var lastReadableWidth: CGFloat = -1

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        func report() {
            guard bounds.width > 0, window != nil else { return }
            let containerTop = convert(bounds.origin, to: nil).y + safeAreaInsets.top
            let readableWidth = readableContentGuide.layoutFrame.width
            guard abs(containerTop - lastContainerTop) > 0.5
                    || abs(readableWidth - lastReadableWidth) > 0.5 else { return }
            lastContainerTop = containerTop
            lastReadableWidth = readableWidth
            let callback = onMeasure
            let bw = bounds.width, ww = window?.bounds.width ?? 0, st = safeAreaInsets.top
            Task { @MainActor in callback?(containerTop, readableWidth, bw, ww, st) }
        }
    }
}
