import CoolapkKit
import SwiftUI
import UIKit

public struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.c001LayoutForm) private var layoutForm
    @Environment(\.c001TrailingSafeInset) private var trailingSafeInset
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.c001UsableWidth) private var usableWidth
    @Environment(\.c001TopSafeInset) private var topSafeInset
    @Environment(\.c001ContainerTopInset) private var containerTopInset // build55 iPad top rule
    @Environment(\.c001ReadableWidth) private var readableWidthEnv // build56 invalidation
    /// Landscape: feed frame is full window (scrollbar/gesture at edge),
    /// 750 card shifted right (97/20, build35) via leading extra.
    private var contentLeadingPad: CGFloat { C001LayoutForm.leadingContentPad(usableWidth: usableWidth, trailingInset: trailingSafeInset) }
    private var contentTrailingPad: CGFloat { C001LayoutForm.trailingContentPad(usableWidth: usableWidth, trailingInset: trailingSafeInset) }

    /// Duo right-rail form: pager extends full window width so the vertical
    /// scroll indicator sits at the screen's right edge; content pads back
    /// by the rail width. Ordinary iPhone / inner portrait (inset 0) untouched.
    private var railInset: CGFloat { C001LayoutForm.railAvoidance(trailingInset: trailingSafeInset) }
    /// Capsule glass max width cap (usable avoiding rail); the glass
    /// itself hugs the capsule total length, left-aligned to the
    /// content column (user定版 build23).
    private var capsuleGlassWidth: CGFloat {
        // Centered between the strip margins: glass hugs the capsule
        // total length, capped at usable minus strip margins (Duo
        // landscape full width 20/20 build36, outer 14/0).
        max(120, C001LayoutForm.stripWidth(usableWidth: usableWidth, trailingInset: trailingSafeInset))
    }
    @State private var viewModel = HomeFeedViewModel()
    @State private var followViewModel = FollowViewModel()
    @State private var selectedDisplayTab: HomeDisplayTab?
    @State private var scrolledDisplayTab: HomeDisplayTab?
    @State private var pendingAlignmentTab: HomeDisplayTab?
    @State private var didAttemptInitialTabResync = false
    @State private var showTabEditor = false
    @State private var fabState = HomeFabState()
    @State private var currentSafeAreaBottom: CGFloat = 0
    @State private var lastRootBottomInset: CGFloat = 0
    @State private var isHoldingTabInsetForReturn = false
    @State private var holdReleaseTask: Task<Void, Never>?
    @State private var avatarLongPressHapticTick = 0
    @State private var menuAvatarsByUID: [String: UIImage] = [:]
    /// Retained home avatar image (build37): the build36 toolbar-item
    /// recreation on foreground return / form change destroys the
    /// AvatarView subtree and its loaded @State, so the avatar
    /// reloaded (flashing a placeholder) on every return whenever
    /// the NSCache entry had been evicted. Keeping the decoded
    /// circular image in HomeView state survives toolbar recreation.
    @State private var retainedHomeAvatarUID: String = ""
    @State private var retainedHomeAvatar: UIImage?
    @State private var homeContainerHeight: CGFloat = 680
    // Pager geometry in a non-observed box: @State here re-rendered the
    // whole home pager/feed on every horizontal scroll frame (build21).
    @State private var pagerBox = HomePagerBox()
    // build48: capsule position from central top rule, no measured seed.
    /// Forms in which the Duo right rail has been seen (build33).
    /// Form switch / foreground return can transiently report a zero
    /// trailing inset; flipping the avatar toolbar placement on that
    /// transient occasionally left it top-left because the system
    /// toolbar did not relayout when the inset came back. Once a form
    /// has shown the rail, the avatar stays in the rail for that form
    /// (ordinary iPhone / inner portrait never see a rail, unchanged).
    /// Build35: the latch is shared across HomeView recreations
    /// (@State alone reset when the view was rebuilt, losing the
    /// latch exactly when the transient hit), and the Duo rail
    /// usable widths (outer 382 / landscape 867) are rail forms by
    /// geometry alone, independent of a transient inset drop.
    nonisolated(unsafe) private static var seenRailFormsShared: Set<C001LayoutForm> = []
    @State private var seenRailForms: Set<C001LayoutForm> = HomeView.seenRailFormsShared
    private var avatarInRail: Bool {
        // Inner portrait (regular) avatar always on the left
        // (build36 user定版). The latch could poison regular:
        // rotating landscape->portrait flips the form while the
        // rail inset has not settled yet, and latchRailForm then
        // recorded regular as a rail form for the whole session.
        guard layoutForm != .regular else { return false }
        return railInset > 0
            || seenRailForms.contains(layoutForm)
            || Self.seenRailFormsShared.contains(layoutForm)
            || abs(usableWidth - 382) < 2
            || abs(usableWidth - 867) < 2
    }
    /// Avatar toolbar item generation (build36): bumped on foreground
    /// return and form change to force the system to recreate the
    /// avatar toolbar item (see toolbar id below).
    @State private var avatarToolbarGeneration = 0
    private func latchRailForm(_ form: C001LayoutForm) {
        // Never latch inner portrait (build36, see avatarInRail).
        guard form != .regular else { return }
        Self.seenRailFormsShared.insert(form)
        if !seenRailForms.contains(form) { seenRailForms.insert(form) }
    }

    public init() {}

    private func pageID(for displayTab: HomeDisplayTab) -> String {
        if case .builtin(.follow) = displayTab {
            return "follow-\(followViewModel.segment.rawValue)"
        }
        return displayTab.id
    }

    public var body: some View {
        let displayTabs: [HomeDisplayTab] = appState.settings.homeTabConfig.visibleDisplayTabs
        let resolvedInitialTab: HomeDisplayTab = {
            if let savedID = appState.homeSelectedDisplayTabID,
               let matched = displayTabs.first(where: { $0.id == savedID }) {
                return matched
            }
            return displayTabs.first ?? .builtin(.feed)
        }()
        let activeDisplayTab: HomeDisplayTab = {
            if let selectedDisplayTab, displayTabs.contains(selectedDisplayTab) {
                return selectedDisplayTab
            }
            return resolvedInitialTab
        }()
        let activeDisplayIndex = displayTabs.firstIndex(of: activeDisplayTab) ?? 0
        let shouldPreserveTabInset = !appState.homeNavigationPath.isEmpty || isHoldingTabInsetForReturn || appState.isTabBarHidden(for: .home)
        let missingTabInset = shouldPreserveTabInset ? max(0, lastRootBottomInset - currentSafeAreaBottom) : 0
        let showsSecondRow = hasSecondRow(for: activeDisplayTab)
        let homeAvatarUID = appState.accounts.activeAccount?.uid ?? ""
        let homeAvatarURL = appState.currentUserProfile?.avatar ?? appState.accounts.activeAccount?.avatar ?? ""

        ScrollViewReader { proxy in
            homeHorizontalPager(
                displayTabs: displayTabs,
                activeDisplayTab: activeDisplayTab,
                activeDisplayIndex: activeDisplayIndex
            )
            // Bottom too: feed extends under the floating tab bar to the
            // screen edge (outer probe feed 570 of win 644 left an empty
            // black band below the content). Overlays (capsule/wheel) stay
            // inside the safe area.
            // Top too (build22): without it the nav-bar zone above the
            // capsule stayed a fixed black band content never entered.
            // Overlay capsule still respects the safe area (below nav bar);
            // feed spacers below are sized from the capsule bottom so the
            // opening layout is unchanged.
            .ignoresSafeArea(.container, edges: railInset > 0 ? [.top, .trailing, .bottom] : [.top, .bottom])
            // No safeAreaInset reservation (build21): it held feed content
            // below the floating capsule, so the glass sat over an empty
            // page-background band (black in dark/OLED) instead of content.
            // The 50pt opening offset now lives as a spacer inside each
            // feed's scroll content: opening layout identical, scrolled
            // content passes under the glass.
            // Top gradient frost BELOW the capsule overlay (build28):
            // central口径 applied outside HomeView blurred the capsule.
            .c001TopGradientFrost(height: C001LayoutForm.topFrostHeight(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingSafeInset, hasSecondRow: showsSecondRow)) // build48: frost to capsule/second-row bottom, no tail
            .overlay(alignment: .top) {
                // Floating category capsule: hug-content capsule background,
                // selected title has no background block. Fixed overlay
                // inside the safe area (below the nav bar on ordinary iPhone,
                // clear of the top safe area), so it stays put while the
                // feed scrolls and never moves/disappears.
                VStack(spacing: 8) {
                    categoryStrip(
                        displayTabs: displayTabs,
                        activeDisplayTab: activeDisplayTab,
                        proxy: proxy,
                        // -4: glass adds 2pt margin each side (build33),
                        // glass outer edges stay on the strip margins.
                        maxWidth: capsuleGlassWidth - 4
                    )
                    // Glass base = capsule total length (hug), not full
                    // width; 2pt glass margin around capsules (build33).
                    .frame(height: 38, alignment: .leading)
                    // System liquid glass only, single layer: no drawn
                    // background color under the glass.
                    .c001CapsuleGlass() // dark-tinted at night (build29)
                    .onGeometryChange(for: CGRect.self) { geo in
                        geo.frame(in: .global)
                    } action: { _, frame in
                        C001ProbeStore.shared.capsule.glass = frame
                    }

                    // Second-level groups (follow segments and every
                    // tab's sub-categories incl. 话题/热门): top
                    // horizontal tab row under the main capsule, same
                    // strip component/style as the category bar
                    // (build26, replacing all right vertical wheels).
                    if showsSecondRow {
                        // Plain text tabs, no glass capsule (build27):
                        // two glass capsule rows stacked looked heavy.
                        secondRowStrip(activeDisplayTab: activeDisplayTab, proxy: proxy)
                            .frame(height: 38, alignment: .leading)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .animation(.snappy(duration: 0.24), value: showsSecondRow)
                // Centered between the strip margins (Duo landscape
                // full width 20/20, build36); first capsule flush
                // with the glass left edge (build24).
                .frame(width: usableWidth, alignment: .center)
                // build70 user试: Duo landscape home only, capsule +
                // second row shift right 8 as a whole (glass x20->28,
                // right 847->855, length unchanged; build69 +14 回退 6).
                .offset(x: (C001LayoutForm.stripLeadingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset) - C001LayoutForm.stripTrailingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset)) / 2
                    + (layoutForm == .wide && railInset > 0 ? 8 : 0))
                .modifier(C001LayoutForm.CapsuleTopAnchorModifier(topSafeInset: topSafeInset)) // build71: measured-origin anchor
            }
            .c001PageBackground()
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .onGeometryChange(for: CGFloat.self) { geo in
                geo.safeAreaInsets.bottom
            } action: { _, newBottom in
                if abs(newBottom - currentSafeAreaBottom) > 0.5 {
                    currentSafeAreaBottom = newBottom
                }
                if appState.homeNavigationPath.isEmpty && !appState.isTabBarHidden(for: .home) && !isHoldingTabInsetForReturn {
                    lastRootBottomInset = newBottom
                }
                if isHoldingTabInsetForReturn && newBottom >= lastRootBottomInset - 2 {
                    holdReleaseTask?.cancel()
                    holdReleaseTask = nil
                    isHoldingTabInsetForReturn = false
                }
            }
            .onChange(of: appState.isTabBarHidden(for: .home)) { wasHidden, isHidden in
                if wasHidden && !isHidden {
                    holdReleaseTask?.cancel()
                    isHoldingTabInsetForReturn = true
                    holdReleaseTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled else { return }
                        isHoldingTabInsetForReturn = false
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { geo in
                geo.size.height
            } action: { _, newHeight in
                if newHeight > 1, abs(newHeight - homeContainerHeight) > 0.5 {
                    homeContainerHeight = newHeight
                }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                // build68: form changed in background -> offset kept
                // old-form points (probe portrait off1902 expect1338).
                pendingAlignmentTab = activeDisplayTab
                didAttemptInitialTabResync = false
                pagerBox.alignGeneration += 1
                pagerBox.lastSettledWidth = 0 // build68: width latch polluted in background
                // Force avatar toolbar item recreation so the system
                // re-places it in the rail (build36, see toolbar id).
                // Single delayed bump (build37): immediate+delayed
                // recreated the toolbar twice per foreground return
                // and flashed; one bump after the safe area settles.
                if avatarInRail {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(450))
                        avatarToolbarGeneration += 1
                    }
                }
                // No scroll snapshot/restore on background return
                // (build42): scroll position has ONE truth -- the
                // system scroll views themselves, whose identity is
                // now stable across form switches (the build37
                // .id(layoutForm) pager rebuild that destroyed the
                // vertical feeds and reset them to the top is
                // deleted). The build35 preserved-offset restore
                // (snapshot on background, retry setContentOffset
                // on return) and the pager re-align scrollTo were
                // a second truth: after folding in the background
                // they stuffed the old form's point offset into
                // the new form's layout, so the page jumped a
                // random segment on return. Both deleted.
            }
            .onDisappear {
                holdReleaseTask?.cancel()
                holdReleaseTask = nil
            }
            // Glass capsule floats over transparent space: no nav-bar
            // background band at all, page background/content shows
            // through under the glass (user定版). The earlier black band
            // was the pager scroll-edge darkening, now hidden above.
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbarVisibility(UIDevice.current.userInterfaceIdiom == .pad ? .hidden : .automatic, for: .navigationBar) // build60 iPad custom overlay
            .overlay(alignment: .top) { if UIDevice.current.userInterfaceIdiom == .pad { ipadTopRowButtons } }
            .navigationTitle("") // build58-probe: empty title placeholder, iPad merge trial (user hypothesis)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if UIDevice.current.userInterfaceIdiom != .pad {
                // Duo rail forms (outer + inner landscape, trailing safe
                // inset >= 60): avatar joins search/bell in the right rail
                // under the signal (system trailing bar items). Leading
                // placement stayed top-left and only landed in the rail
                // after a background-return toolbar relayout; the changing
                // item id forces toolbar rebuild on form switch so it is
                // resident in the rail without backgrounding.
                // Build36 root cause (avatar occasionally top-right
                // after background return, landscape): placement was
                // already .topBarTrailing (avatar sat top-RIGHT by the
                // clock, not top-left), so the build33/35 latch and
                // geometry fixes could not cure it. On foreground
                // return the system toolbar relayouts while the rail
                // safe area is still settling: the spacer-separated
                // first trailing item (avatar) lands in the top bar
                // row while the grouped search/bell go to the rail,
                // and the avatar item is not relaid out afterwards.
                // Changing the item id forces the system to recreate
                // and re-place it; generation bumps on foreground
                // return (immediate + delayed, after safe area
                // settles) and on form change.
                ToolbarItem(
                    id: avatarInRail ? "home-avatar-rail-\(avatarToolbarGeneration)" : "home-avatar-leading-\(avatarToolbarGeneration)",
                    placement: UIDevice.current.userInterfaceIdiom == .pad ? .navigation : (avatarInRail ? .topBarTrailing : .topBarLeading) // build58-probe: semantic placement so iPad toolbar shares tab bar row
                ) {
                    homeAvatarMenuButton
                }
                .c001VerticalPreferred() // custom avatar view: rail, not top bar (build44)

                // Avatar is its own glass button, not joined with
                // search/bell in one shared glass capsule (build24):
                // a fixed toolbar spacer breaks the shared background
                // grouping between the avatar and the trailing pair.
                if UIDevice.current.userInterfaceIdiom != .pad { ToolbarSpacer(.fixed, placement: .topBarTrailing) } // build58-probe: spacer may pin nav row on iPad

                // Top search button only when the tab bar has no
                // search tab (build35): tabbar 搜索 selected -> top
                // button hidden, otherwise shown.
                if !appState.settings.rootTabConfig.visibleTabs.contains(.search) {
                    ToolbarItem(placement: UIDevice.current.userInterfaceIdiom == .pad ? .primaryAction : .topBarTrailing) {
                        Button {
                            appState.push(.search)
                        } label: {
                            Label("搜索", systemImage: "magnifyingglass")
                                .labelStyle(.iconOnly)
                        }
                        .accessibilityLabel("搜索")
                    }

                    // Search and envelope separate capsules, not
                    // joined in one shared glass (build45, same
                    // spacer口径 as avatar/profile). Inside the
                    // search-visible branch so hiding search does
                    // not leave a double spacer before envelope.
                    if UIDevice.current.userInterfaceIdiom != .pad { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                }

                ToolbarItem(placement: UIDevice.current.userInterfaceIdiom == .pad ? .primaryAction : .topBarTrailing) {
                    Button {
                        appState.push(.messages)
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "envelope") // build44: envelope unified with profile (user定版); unread badge retained
                            if appState.hasUnreadMessages {
                                Circle()
                                    .fill(.red)
                                    .frame(width: 8, height: 8)
                                    .offset(x: 3, y: -2)
                            }
                        }
                    }
                    .accessibilityLabel("消息")
                }
                .c001VerticalPreferred() // badge ZStack is a custom view (build44)
                }
            }
            .onChange(of: railInset) { _, inset in
                if inset > 0 { latchRailForm(layoutForm) }
            }
            .onChange(of: usableWidth) { _, _ in
                // build68: rotate/fold/background form change.
                pendingAlignmentTab = activeDisplayTab
                didAttemptInitialTabResync = false
                pagerBox.alignGeneration += 1
            }
            .onChange(of: layoutForm) { _, form in
                if railInset > 0 { latchRailForm(form) }
                // Same recreation on form switch (build36): returning
                // to a rail form reuses the old item id otherwise.
                avatarToolbarGeneration += 1
            }
            .onAppear {
                seenRailForms = Self.seenRailFormsShared
                if railInset > 0 { latchRailForm(layoutForm) }
            }
            .sheet(isPresented: $showTabEditor) {
                HomeTabsEditorSheet()
            }
            .onChange(of: displayTabs) { _, newTabs in
                if let current = selectedDisplayTab, !newTabs.contains(current) {
                    let fallback = newTabs.first ?? .builtin(.feed)
                    pendingAlignmentTab = nil
                    selectedDisplayTab = fallback
                    scrolledDisplayTab = fallback
                } else if let current = selectedDisplayTab, current != newTabs.first {
                    pendingAlignmentTab = current
                    didAttemptInitialTabResync = false
                }
            }
            .onChange(of: scrolledDisplayTab) { _, newTab in
                if let pending = pendingAlignmentTab, newTab != pending {
                    return
                }
                if let newTab, newTab != selectedDisplayTab, displayTabs.contains(newTab) {
                    pendingAlignmentTab = nil
                    selectedDisplayTab = newTab
                }
            }
            .onChange(of: activeDisplayTab) { _, newTab in
                appState.homeSelectedDisplayTabID = newTab.id
                if case let .builtin(builtin) = newTab {
                    appState.homeSelectedTab = builtin
                }
                fabState.syncForActivePage(pageID: pageID(for: newTab))
                if scrolledDisplayTab != newTab, pendingAlignmentTab == nil {
                    withAnimation(.snappy(duration: 0.24)) {
                        scrolledDisplayTab = newTab
                    }
                }
            }
            .onChange(of: followViewModel.segment) { _, _ in
                if case .builtin(.follow) = activeDisplayTab {
                    fabState.syncForActivePage(pageID: pageID(for: activeDisplayTab))
                }
            }
            .onChange(of: appState.settings.autoExpandCategoryWheelOnScroll) { _, enabled in
                fabState.syncAutoExpandWheel(enabled, activePageID: pageID(for: activeDisplayTab))
            }
            .task(id: appState.accounts.accounts.map { "\($0.uid)|\($0.avatar)" }.joined(separator: ",")) {
                for account in appState.accounts.accounts where !account.avatar.isEmpty {
                    if let cached = ImagePipeline.cachedImageSync(urlString: account.avatar, maxPixelSize: 120)
                        ?? ImagePipeline.cachedAnyImageSync(urlString: account.avatar) {
                        menuAvatarsByUID[account.uid] = Self.circularMenuAvatar(cached.image)
                    } else if let loaded = await ImagePipeline.shared.loadImage(urlString: account.avatar, maxPixelSize: 120) {
                        guard !Task.isCancelled else { return }
                        menuAvatarsByUID[account.uid] = Self.circularMenuAvatar(loaded.image)
                    }
                }
            }
            .task(id: "home-avatar|\(homeAvatarUID)|\(homeAvatarURL)") {
                guard !homeAvatarUID.isEmpty, !homeAvatarURL.isEmpty else { return }
                if let cached = ImagePipeline.cachedImageSync(urlString: homeAvatarURL, maxPixelSize: 240)
                    ?? ImagePipeline.cachedAnyImageSync(urlString: homeAvatarURL) {
                    retainedHomeAvatarUID = homeAvatarUID
                    retainedHomeAvatar = Self.circularMenuAvatar(cached.image, pointSize: 28)
                } else if let loaded = await ImagePipeline.shared.loadImage(urlString: homeAvatarURL, maxPixelSize: 240) {
                    guard !Task.isCancelled else { return }
                    retainedHomeAvatarUID = homeAvatarUID
                    retainedHomeAvatar = Self.circularMenuAvatar(loaded.image, pointSize: 28)
                }
            }
            .onAppear {
                let target = resolvedInitialTab
                if selectedDisplayTab != target {
                    selectedDisplayTab = target
                }
                if scrolledDisplayTab != target {
                    scrolledDisplayTab = target
                }
                if target != displayTabs.first {
                    pendingAlignmentTab = target
                    didAttemptInitialTabResync = false
                } else {
                    pendingAlignmentTab = nil
                }
                fabState.syncAutoExpandWheel(
                    appState.settings.autoExpandCategoryWheelOnScroll,
                    activePageID: pageID(for: target)
                )
            }
            .task(id: "\(appState.isSessionBootstrapped)|\(appState.settings.onboardingCompleted)") {
                guard appState.isSessionBootstrapped,
                      appState.settings.onboardingCompleted,
                      !appState.didSyncServerTabsThisLaunch else { return }
                appState.didSyncServerTabsThisLaunch = true
                guard let fetched = try? await API.homeTabChannels(), !fetched.isEmpty else { return }
                var config = appState.settings.homeTabConfig
                config.didAutoFetchServerTabs = true
                let result = HomeTabConfiguration.mergeServerTabs(
                    fetched,
                    into: &config.serverTabs,
                    hiddenIDs: &config.hiddenServerTabIDs,
                    defaultHidden: false
                )
                if result.hasChanges || config != appState.settings.homeTabConfig {
                    appState.settings.homeTabConfig = config
                }
            }
            .task(id: "\(appState.isSessionBootstrapped)|\(appState.settings.onboardingCompleted)|\(appState.sessionVersion)|\(appState.settings.enableCloudFollowLoad)|\(activeDisplayTab.id)|\(followViewModel.segment.rawValue)") {
                guard appState.isSessionBootstrapped, appState.settings.onboardingCompleted else { return }
                switch activeDisplayTab {
                case let .builtin(tab):
                    if tab == .follow {
                        await followViewModel.loadInitial(segment: followViewModel.segment, appState: appState)
                    } else {
                        await viewModel.loadInitial(tab: tab, appState: appState)
                    }
                case let .server(sTab):
                    await viewModel.loadInitialServerTab(sTab, appState: appState)
                }
            }
            .onChange(of: appState.feedRefreshTrigger) { _, _ in
                guard appState.settings.onboardingCompleted else { return }
                Task {
                    switch activeDisplayTab {
                    case let .builtin(tab):
                        if tab == .follow {
                            await followViewModel.loadInitial(segment: followViewModel.segment, appState: appState, force: true)
                        } else {
                            await viewModel.loadInitial(tab: tab, appState: appState, force: true)
                        }
                    case let .server(sTab):
                        await viewModel.loadInitialServerTab(sTab, appState: appState, force: true)
                    }
                }
            }
            .onChange(of: appState.homeDoubleTapTrigger) { _, _ in
                withAnimation(.snappy) {
                    if case .builtin(.follow) = activeDisplayTab {
                        proxy.scrollTo("follow-top-\(followViewModel.segment.rawValue)", anchor: .top)
                    } else {
                        proxy.scrollTo("home-top-\(activeDisplayTab.id)", anchor: .top)
                    }
                    fabState.expandForScrollToTop(pageID: pageID(for: activeDisplayTab))
                }
                Task {
                    switch activeDisplayTab {
                    case let .builtin(tab):
                        if tab == .follow {
                            await followViewModel.loadInitial(segment: followViewModel.segment, appState: appState, force: true)
                        } else {
                            await viewModel.loadInitial(tab: tab, appState: appState, force: true)
                        }
                    case let .server(sTab):
                        await viewModel.loadInitialServerTab(sTab, appState: appState, force: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func homeHorizontalPager(
        displayTabs: [HomeDisplayTab],
        activeDisplayTab: HomeDisplayTab,
        activeDisplayIndex: Int
    ) -> some View {
        ScrollViewReader { horizontalProxy in
            GeometryReader { pagerGeo in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(displayTabs.enumerated()), id: \.element) { tabIdx, dTab in
                        homePagerSlot(
                            tabIdx: tabIdx,
                            dTab: dTab,
                            activeDisplayTab: activeDisplayTab,
                            activeDisplayIndex: activeDisplayIndex
                        )
                        .frame(width: pagerGeo.size.width)
                        .frame(maxHeight: .infinity)
                        .id(dTab)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned) // build68: slot width = window (951) incl rail, container usable 867; paging snapped by container and drifted 84/page
            .scrollPosition(id: $scrolledDisplayTab)
            // No scrollEdgeEffectHidden on the pager (build24): hiding the
            // pager's top edge also suppressed the inner vertical feeds'
            // soft gradient frost (secondary pagers never hid it and the
            // effect shows there). Inner feeds carry .soft for .top.
            .clipped()
            .preference(key: C001FeedWidthPreferenceKey.self, value: pagerGeo.size)
            .preference(
                key: C001PagerPreferenceKey.self,
                value: C001PagerProbe(
                    offsetX: pagerBox.offsetX,
                    pageWidth: pagerGeo.size.width,
                    index: activeDisplayIndex
                )
            )
            .onScrollGeometryChange(for: HomePagerGeometry.self) { geo in
                HomePagerGeometry(
                    pageWidth: pagerGeo.size.width,
                    containerWidth: geo.containerSize.width,
                    contentWidth: geo.contentSize.width,
                    offsetX: geo.contentOffset.x + geo.contentInsets.leading
                )
            } action: { _, pagerGeo in
                pagerBox.offsetX = pagerGeo.offsetX
                pagerBox.containerWidth = pagerGeo.containerWidth
                syncInitialHorizontalPage(pagerGeo: pagerGeo, displayTabs: displayTabs, proxy: horizontalProxy)
            }
            }
        }
    }

    @ViewBuilder
    private func homePagerSlot(
        tabIdx: Int,
        dTab: HomeDisplayTab,
        activeDisplayTab: HomeDisplayTab,
        activeDisplayIndex: Int
    ) -> some View {
        if abs(tabIdx - activeDisplayIndex) <= 1 {
            switch dTab {
            case let .builtin(tab):
                tabContent(for: tab, activeDisplayTab: activeDisplayTab)
            case let .server(sTab):
                serverTabContent(for: sTab, activeDisplayTab: activeDisplayTab)
            }
        } else {
            Color.clear
        }
    }

    private func preheatUpcomingMedia(in rows: [HomeFeedRow], from index: Int) {
        ImagePipeline.shared.preheatRows(rows, from: index)
    }

    /// Build26: every second-level grouping (follow segments, tab
    /// sub-categories) uses the top horizontal tab row; no vertical
    /// wheel anywhere on home.
    private func hasSecondRow(for displayTab: HomeDisplayTab) -> Bool {
        guard case let .builtin(builtinTab) = displayTab else { return false }
        if builtinTab == .follow { return true }
        // Topic has very many second-level tabs: vertical tab column
        // on the left instead of the horizontal second row (build30).
        if builtinTab == .topic { return false }
        return (viewModel.subCategoriesByTab[builtinTab]?.count ?? 0) > 1
    }

    @ViewBuilder
    private func secondRowStrip(activeDisplayTab: HomeDisplayTab, proxy: ScrollViewProxy) -> some View {
        if activeDisplayTab == .builtin(.follow) {
            ToolbarCategoryStrip(
                style: .plainText,
                items: FollowSegment.allCases,
                selection: followViewModel.segment,
                titleProvider: { $0.rawValue },
                maxWidth: capsuleGlassWidth,
                onSelect: { seg in
                    withAnimation(.snappy(duration: 0.24)) {
                        followViewModel.segment = seg
                    }
                },
                onReselect: { seg in
                    withAnimation(.snappy) {
                        proxy.scrollTo("follow-top-\(seg.rawValue)", anchor: .top)
                    }
                }
            )
        } else if case let .builtin(builtinTab) = activeDisplayTab,
                  let subCategories = viewModel.subCategoriesByTab[builtinTab], subCategories.count > 1 {
            ToolbarCategoryStrip(
                style: .plainText,
                items: subCategories,
                selection: viewModel.selectedSubCategoryByTab[builtinTab],
                titleProvider: \.title,
                maxWidth: capsuleGlassWidth,
                onSelect: { item in
                    Task { await viewModel.selectSubCategory(item, for: builtinTab, appState: appState) }
                },
                onReselect: { _ in
                    withAnimation(.snappy) {
                        proxy.scrollTo("home-top-\(HomeDisplayTab.builtin(builtinTab).id)", anchor: .top)
                    }
                }
            )
            .id(builtinTab)
        }
    }

    @ViewBuilder
    private func categoryStrip(
        displayTabs: [HomeDisplayTab],
        activeDisplayTab: HomeDisplayTab,
        proxy: ScrollViewProxy,
        maxWidth: CGFloat?
    ) -> some View {
        ToolbarCategoryStrip(
            items: displayTabs,
            selection: activeDisplayTab,
            titleProvider: \.title,
            maxWidth: maxWidth,
            budget: maxWidth == nil
                ? ToolbarStripBudget(
                    hasBackButton: false,
                    extraLeadingWidth: 66,
                    trailingIconCount: 2,
                    iPadMaxCap: 560
                )
                : nil,
            onSelect: { tab in
                withAnimation(.snappy(duration: 0.24)) {
                    pendingAlignmentTab = nil
                    selectedDisplayTab = tab
                }
            },
            onReselect: { tab in
                withAnimation(.snappy) {
                    proxy.scrollTo("home-top-\(tab.id)", anchor: .top)
                    fabState.expandForScrollToTop(pageID: tab.id)
                }
            },
            onFirstItemFrame: { frame in
                C001ProbeStore.shared.capsule.firstCapsule = frame
            }
        )
    }

    @ViewBuilder
    // build60 iPad: system never merged nav toolbar into tab bar
    // row (probe cTop150, nav y96-150 under tab y32-76, three
    // system trials failed). Custom overlay on tab bar row,
    // system glass circles; nav bar hidden at root only.
    private var ipadTopRowButtons: some View {
        HStack(spacing: 12) {
            homeAvatarMenuButton
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: .circle)
            Spacer()
            if !appState.settings.rootTabConfig.visibleTabs.contains(.search) {
                Button { appState.push(.search) } label: {
                    Image(systemName: "magnifyingglass").frame(width: 44, height: 44)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("搜索")
            }
            Button { appState.push(.messages) } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "envelope").frame(width: 44, height: 44)
                    if appState.hasUnreadMessages {
                        Circle().fill(.red).frame(width: 8, height: 8).offset(x: -6, y: 6)
                    }
                }
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("消息")
        }
        .padding(.horizontal, 14)
        .offset(y: -60) // overlay origin 96 -> tab row y36
    }

    private var homeAvatarMenuButton: some View {
        Menu {
            Section("快捷功能") {
                Button {
                    appState.push(.page(link: "/main/headline", title: "头条"))
                } label: {
                    Label("头条", systemImage: "newspaper")
                }

                Button {
                    showTabEditor = true
                } label: {
                    Label("编辑主页分类", systemImage: "slider.horizontal.3")
                }
            }

            Section("我的内容") {
                Button {
                    appState.push(.followFeed())
                } label: {
                    Label("我的关注（动态与板块）", systemImage: "person.2")
                }

                Button {
                    appState.push(.favorites())
                } label: {
                    Label("我的收藏", systemImage: "star")
                }

                Button {
                    appState.push(.history())
                } label: {
                    Label("浏览历史", systemImage: "clock")
                }

                Button {
                    appState.push(.localFollowList())
                } label: {
                    Label(appState.accounts.isLoggedIn ? "悄悄关注" : "本机关注", systemImage: "person.badge.shield.checkmark")
                }

                Button {
                    appState.push(.myRecentVisits())
                } label: {
                    Label("我的常去", systemImage: "location")
                }

                Button {
                    appState.push(.myLikes())
                } label: {
                    Label("我的赞", systemImage: "hand.thumbsup")
                }

                Button {
                    appState.push(.myReplies())
                } label: {
                    Label("我的回复", systemImage: "bubble.left.and.bubble.right")
                }
            }

            if !appState.accounts.accounts.isEmpty {
                Section("切换账号") {
                    ForEach(appState.accounts.accounts) { account in
                        let isCurrent = (appState.accounts.activeUID == account.uid && !account.needsRelogin)
                        Button {
                            if account.needsRelogin {
                                appState.showLoginSheet = true
                            } else if !isCurrent {
                                Task {
                                    do {
                                        try await appState.accounts.switchTo(uid: account.uid)
                                        appState.notifyAccountSessionChanged()
                                        appState.showToast("已切换到 \(account.displayName)")
                                    } catch {
                                        appState.showToast(error.localizedDescription)
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                if let preRendered = menuAvatarsByUID[account.uid] {
                                    Image(uiImage: preRendered)
                                } else if let cached = ImagePipeline.cachedImageSync(urlString: account.avatar, maxPixelSize: 120)
                                    ?? ImagePipeline.cachedAnyImageSync(urlString: account.avatar) {
                                    Image(uiImage: Self.circularMenuAvatar(cached.image))
                                } else {
                                    Image(systemName: "person.crop.circle")
                                }
                                Text(isCurrent ? "\(account.displayName)（当前）" : account.displayName)
                            }
                        }
                    }

                    Button {
                        appState.push(.accounts())
                    } label: {
                        Label("账号管理", systemImage: "person.2.badge.key")
                    }
                }
            }
        } label: {
            if let active = appState.accounts.activeAccount {
                let avatarURL = appState.currentUserProfile?.avatar ?? active.avatar
                if retainedHomeAvatarUID == active.uid, let retainedHomeAvatar {
                    // Frame-0 image across toolbar-item recreation
                    // (build37, see retainedHomeAvatar).
                    Image(uiImage: retainedHomeAvatar)
                        .resizable()
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                } else {
                    AvatarView(url: avatarURL, size: 28)
                }
            } else {
                Image(systemName: "person.crop.circle")
            }
        } primaryAction: {
            if let active = appState.accounts.activeAccount {
                let avatarURL = appState.currentUserProfile?.avatar ?? active.avatar
                appState.push(.user(
                    uid: active.uid,
                    initialUsername: appState.currentUserProfile?.username ?? active.displayName,
                    initialAvatar: avatarURL,
                    transitionID: nil
                ))
            } else {
                appState.showLoginSheet = true
            }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35).onEnded { _ in
                avatarLongPressHapticTick &+= 1
            }
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: avatarLongPressHapticTick)
        .accessibilityLabel(appState.accounts.isLoggedIn ? "个人主页" : "登录")
    }

    private static func circularMenuAvatar(_ image: UIImage, pointSize: CGFloat = 24) -> UIImage {
        let size = CGSize(width: pointSize, height: pointSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
            image.draw(in: CGRect(origin: .zero, size: size))
        }.withRenderingMode(.alwaysOriginal)
    }

    @ViewBuilder
    private func tabContent(for tab: HomeTabType, activeDisplayTab: HomeDisplayTab) -> some View {
        if tab == .follow {
            let activeSeg = followViewModel.segment
            FollowSegmentPageView(
                viewModel: followViewModel,
                seg: activeSeg,
                trailingRailInset: contentTrailingPad,
                leadingExtra: contentLeadingPad,
                railInset: railInset,
                topSpacerHeight: C001LayoutForm.topContentOpening(topSafeInset: topSafeInset, containerTopInset: containerTopInset, hasSecondRow: true),
                isActivePage: HomeDisplayTab.builtin(.follow) == activeDisplayTab,
                onScrollMetrics: { oldMetrics, newMetrics in
                    fabState.recordScroll(
                        pageID: "follow-\(activeSeg.rawValue)",
                        oldOffset: oldMetrics.offset,
                        newOffset: newMetrics.offset,
                        isAtBottom: newMetrics.isAtBottom,
                        isActivePage: HomeDisplayTab.builtin(.follow) == activeDisplayTab
                    )
                }
            )
        } else {
            let rows = viewModel.rowsByTab[tab] ?? []
            let isLoading = viewModel.loadingTabs.contains(tab)
            let hasLoaded = viewModel.loadedTabs.contains(tab)

            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: C001LayoutForm.topContentOpening(topSafeInset: topSafeInset, containerTopInset: containerTopInset, hasSecondRow: tab != .topic && (viewModel.subCategoriesByTab[tab]?.count ?? 0) > 1)).id("home-top-\(HomeDisplayTab.builtin(tab).id)")
                    LazyVStack(spacing: 10) {
                        if (!hasLoaded || isLoading) && rows.isEmpty {
                            ProgressView()
                                .frame(maxWidth: .infinity, minHeight: 280)
                                .padding(.vertical, 48)
                        } else if let error = viewModel.errorByTab[tab], rows.isEmpty {
                            ContentUnavailableView {
                                Label("加载失败", systemImage: "wifi.exclamationmark")
                            } description: {
                                Text(error)
                            } actions: {
                                Button("重试") {
                                    Task { await viewModel.loadInitial(tab: tab, appState: appState, force: true) }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .frame(maxWidth: .infinity, minHeight: 280)
                            .padding(.vertical, 32)
                        } else if rows.isEmpty {
                            ContentUnavailableView("暂无内容", systemImage: "tray")
                                .frame(maxWidth: .infinity, minHeight: 280)
                                .padding(.vertical, 32)
                        } else {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                HomeRowRenderer(row: row)
                                    .onAppear {
                                        preheatUpcomingMedia(in: rows, from: index)
                                        if index >= rows.count - 8 {
                                            Task { await viewModel.loadMore(tab: tab, appState: appState) }
                                        }
                                    }
                            }

                            if viewModel.loadingMoreTabs.contains(tab) {
                                ProgressView()
                                    .padding(.vertical, 16)
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
                .background {
                    // Capsule probe: actual card column frame (cards inset
                    // 12pt inside it), active page only.
                    if HomeDisplayTab.builtin(tab) == activeDisplayTab {
                        Color.clear.onGeometryChange(for: HomeProbeColumnGeometry.self) { geo in
                            // x/width only: global y changes every scroll
                            // frame and must never reach root state.
                            let frame = geo.frame(in: .global).insetBy(dx: 12, dy: 0)
                            return HomeProbeColumnGeometry(x: frame.minX, width: frame.width)
                        } action: { _, column in
                            C001ProbeStore.shared.capsule.card = CGRect(x: column.x, y: 0, width: column.width, height: 0)
                        }
                    }
                }
                .padding(.leading, contentLeadingPad + (tab == .topic ? topicTabColumnWidth + 8 : 0))
                .padding(.trailing, contentTrailingPad)
                .background {
                    ActiveContentScrollViewBinder(
                        isActive: HomeDisplayTab.builtin(tab) == activeDisplayTab
                    )
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                }
            }
            .onScrollGeometryChange(for: VerticalScrollMetrics.self) { geo in
                VerticalScrollMetrics(geometry: geo)
            } action: { oldMetrics, newMetrics in
                fabState.recordScroll(
                    pageID: HomeDisplayTab.builtin(tab).id,
                    oldOffset: oldMetrics.offset,
                    newOffset: newMetrics.offset,
                    isAtBottom: newMetrics.isAtBottom,
                    isActivePage: HomeDisplayTab.builtin(tab) == activeDisplayTab
                )
            }
            .refreshable {
                await viewModel.loadInitial(tab: tab, appState: appState, force: true)
            }
            .scrollEdgeEffectHidden(true, for: .top) // build79 explicit frost only // gradient frosted glass above the capsule, content shows through (system scroll edge)
            .overlay(alignment: .topLeading) {
                if tab == .topic {
                    // Topic total width = other pages (build35): tab
                    // column left edge on the card left margin
                    // (landscape 97, outer 14, portrait 16), content
                    // card right edge on the usual right margin, so
                    // tab column + gap + content span exactly the
                    // 750/368/637 card column.
                    topicVerticalTabs
                        .padding(.leading, C001LayoutForm.contentLeadingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset))
                }
            }
        }
    }

    /// Topic second-level tabs are numerous (build30): left vertical
    /// tab column + content on the right, avoiding the right rail.
    /// Plain-text style matching the horizontal second row: selected
    /// bold with an accent bar, no glass capsule.
    private var topicTabColumnWidth: CGFloat { layoutForm == .compact ? 90 : 102 } // build32: wider + larger font, 4-char titles fit

    @ViewBuilder
    private var topicVerticalTabs: some View {
        let items = viewModel.subCategoriesByTab[.topic] ?? []
        let selection = viewModel.selectedSubCategoryByTab[.topic]
        VStack(spacing: 0) {
            Color.clear.frame(height: C001LayoutForm.topContentOpening(topSafeInset: topSafeInset, containerTopInset: containerTopInset))
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(items) { item in
                            let isSelected = item == selection
                            Button {
                                Task { await viewModel.selectSubCategory(item, for: .topic, appState: appState) }
                            } label: {
                                HStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(isSelected ? Color.accentColor : Color.clear)
                                        .frame(width: 3, height: 18)
                                    Text(item.title)
                                        .font(.headline.weight(isSelected ? .bold : .regular))
                                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                        }
                    }
                    .padding(.bottom, 96)
                }
                .onChange(of: selection?.id) { _, newID in
                    guard let newID else { return }
                    withAnimation(.snappy(duration: 0.24)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
        .frame(width: topicTabColumnWidth)
        .frame(maxHeight: .infinity)
    }
    @ViewBuilder
    private func serverTabContent(for tab: ServerHomeTab, activeDisplayTab: HomeDisplayTab) -> some View {
        let rows = viewModel.serverRowsByID[tab.id] ?? []
        let isLoading = viewModel.loadingServerTabIDs.contains(tab.id)
        let errorMessage = viewModel.errorByServerTabID[tab.id]

        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: C001LayoutForm.topContentOpening(topSafeInset: topSafeInset, containerTopInset: containerTopInset)).id("home-top-\(HomeDisplayTab.server(tab).id)")
                LazyVStack(spacing: 10) {
                    if isLoading && rows.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 280)
                            .padding(.vertical, 48)
                    } else if let errorMessage, rows.isEmpty {
                        ContentUnavailableView {
                            Label("加载失败", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(errorMessage)
                        } actions: {
                            Button("重试") {
                                Task { await viewModel.loadInitialServerTab(tab, appState: appState, force: true) }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, minHeight: 280)
                        .padding(.vertical, 32)
                    } else if rows.isEmpty {
                        ContentUnavailableView("暂无内容", systemImage: "tray")
                            .frame(maxWidth: .infinity, minHeight: 280)
                            .padding(.vertical, 32)
                    } else {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            HomeRowRenderer(row: row)
                                .onAppear {
                                    preheatUpcomingMedia(in: rows, from: index)
                                    if index >= rows.count - 8 {
                                        Task { await viewModel.loadMoreServerTab(tab, appState: appState) }
                                    }
                                }
                        }
                        if viewModel.loadingMoreServerTabIDs.contains(tab.id) {
                            ProgressView()
                                .padding(.vertical, 16)
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .background {
                if HomeDisplayTab.server(tab) == activeDisplayTab {
                    Color.clear.onGeometryChange(for: HomeProbeColumnGeometry.self) { geo in
                        let frame = geo.frame(in: .global).insetBy(dx: 12, dy: 0)
                        return HomeProbeColumnGeometry(x: frame.minX, width: frame.width)
                    } action: { _, column in
                        C001ProbeStore.shared.capsule.card = CGRect(x: column.x, y: 0, width: column.width, height: 0)
                    }
                }
            }
            .padding(.leading, contentLeadingPad)
            .padding(.trailing, contentTrailingPad)
            .background {
                ActiveContentScrollViewBinder(
                    isActive: HomeDisplayTab.server(tab) == activeDisplayTab
                )
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            }
        }
        .onScrollGeometryChange(for: VerticalScrollMetrics.self) { geo in
            VerticalScrollMetrics(geometry: geo)
        } action: { oldMetrics, newMetrics in
            fabState.recordScroll(
                pageID: HomeDisplayTab.server(tab).id,
                oldOffset: oldMetrics.offset,
                newOffset: newMetrics.offset,
                isAtBottom: newMetrics.isAtBottom,
                isActivePage: HomeDisplayTab.server(tab) == activeDisplayTab
            )
        }
        .refreshable {
            await viewModel.loadInitialServerTab(tab, appState: appState, force: true)
        }
        .scrollEdgeEffectHidden(true, for: .top) // build79 explicit frost only // gradient frosted glass above the capsule, content shows through (system scroll edge)
    }

    private struct HomePagerGeometry: Equatable {
        let pageWidth: CGFloat
        let containerWidth: CGFloat
        let contentWidth: CGFloat
        let offsetX: CGFloat
    }

    private func syncInitialHorizontalPage(
        pagerGeo: HomePagerGeometry,
        displayTabs: [HomeDisplayTab],
        proxy: ScrollViewProxy
    ) {
        // build67: rotate/fold changes page width while offset
        // stays in points -> two pages overlap (home 我的关注
        // screenshot). Active tab is the truth: mark it pending
        // and let the existing sync re-align by identity.
        if pagerGeo.pageWidth > 0 {
            if pagerBox.lastSettledWidth > 0,
               abs(pagerGeo.pageWidth - pagerBox.lastSettledWidth) > 1,
               let active = selectedDisplayTab, displayTabs.contains(active) {
                pendingAlignmentTab = active
                didAttemptInitialTabResync = false
                pagerBox.alignGeneration += 1
            }
            pagerBox.lastSettledWidth = pagerGeo.pageWidth
        }
        // build68 self-heal: settled on active tab but offset
        // misaligned (background-return state pollution: stale
        // pending-clear task / width latch) -> re-arm every time,
        // not one-shot. During a user swipe scrolled != selected
        // or offset is moving toward the neighbour, so no fight.
        if pendingAlignmentTab == nil, pagerGeo.pageWidth > 0,
           let active = selectedDisplayTab, scrolledDisplayTab == active,
           let idx = displayTabs.firstIndex(of: active),
           abs(pagerGeo.offsetX - CGFloat(idx) * pagerGeo.pageWidth) > 2 {
            pendingAlignmentTab = active
            didAttemptInitialTabResync = false
            pagerBox.alignGeneration += 1
        }
        guard let targetTab = pendingAlignmentTab,
              pagerGeo.pageWidth > 0,
              let targetIndex = displayTabs.firstIndex(of: targetTab) else { return }
        let expectedX = CGFloat(targetIndex) * pagerGeo.pageWidth // build68: slot/window width, not usable container (probe off1734 vs expect1902)
        guard pagerGeo.contentWidth >= expectedX + pagerGeo.pageWidth - 2 else { return }
        if abs(pagerGeo.offsetX - expectedX) <= 2 {
            pendingAlignmentTab = nil
            return
        }
        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            proxy.scrollTo(targetTab, anchor: .leading)
        }
        guard !didAttemptInitialTabResync else { return }
        didAttemptInitialTabResync = true
        let generation = pagerBox.alignGeneration
        Task { @MainActor in
            var resetTx = Transaction(animation: nil)
            resetTx.disablesAnimations = true
            withTransaction(resetTx) {
                if pendingAlignmentTab == targetTab {
                    scrolledDisplayTab = nil
                }
            }
            await Task.yield()
            guard pendingAlignmentTab == targetTab else { return }
            var jumpTx = Transaction(animation: nil)
            jumpTx.disablesAnimations = true
            withTransaction(jumpTx) {
                scrolledDisplayTab = targetTab
                proxy.scrollTo(targetTab, anchor: .leading)
            }
            try? await Task.sleep(for: .milliseconds(350))
            // build68: only clear if no newer align was armed
            // (background return then rotate re-arms same tab;
            // the stale task clearing it left offset misaligned).
            if pendingAlignmentTab == targetTab, pagerBox.alignGeneration == generation {
                pendingAlignmentTab = nil
            }
        }
    }
}

struct HomeTabsEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var draftDisplayTabs: [HomeDisplayTab] = []
    @State private var draftHidden: Set<HomeTabType> = []
    @State private var draftHiddenServerIDs: Set<String> = []
    @State private var isFetchingServerTabs = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(draftDisplayTabs) { dTab in
                        switch dTab {
                        case let .builtin(tab):
                            HStack {
                                Image(systemName: tab == .feed ? "checkmark.circle.fill" : (draftHidden.contains(tab) ? "circle" : "checkmark.circle.fill"))
                                    .foregroundStyle(tab == .feed || !draftHidden.contains(tab) ? Color.accentColor : Color.secondary)
                                    .onTapGesture {
                                        guard tab != .feed else { return }
                                        if draftHidden.contains(tab) {
                                            draftHidden.remove(tab)
                                        } else {
                                            draftHidden.insert(tab)
                                        }
                                    }
                                Text(tab.label)
                                Spacer()
                                if tab == .feed {
                                    Text("固定显示")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .deleteDisabled(true)
                        case let .server(sTab):
                            let isVisible = !draftHiddenServerIDs.contains(sTab.id)
                            HStack {
                                Image(systemName: isVisible ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isVisible ? Color.accentColor : Color.secondary)
                                    .onTapGesture {
                                        if draftHiddenServerIDs.contains(sTab.id) {
                                            draftHiddenServerIDs.remove(sTab.id)
                                        } else {
                                            draftHiddenServerIDs.insert(sTab.id)
                                        }
                                    }
                                Text(sTab.title)
                                Spacer()
                                Text("服务端")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onMove { indices, newOffset in
                        draftDisplayTabs.move(fromOffsets: indices, toOffset: newOffset)
                    }
                    .onDelete { indices in
                        for idx in indices.sorted(by: >) {
                            guard idx < draftDisplayTabs.count else { continue }
                            if case let .server(sTab) = draftDisplayTabs[idx] {
                                draftDisplayTabs.remove(at: idx)
                                draftHiddenServerIDs.remove(sTab.id)
                            }
                        }
                    }
                } header: {
                    Text("勾选显示分类，拖动右侧手柄调整顺序（支持本机与服务端分类混合排序）")
                }

                Section {
                    Button {
                        Task { await fetchServerTabs() }
                    } label: {
                        HStack {
                            Text("手动从服务端获取分类列表")
                            Spacer()
                            if isFetchingServerTabs {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isFetchingServerTabs)

                    Button("恢复默认顺序") {
                        let def = HomeTabConfiguration()
                        draftDisplayTabs = def.allDisplayTabs
                        draftHidden = def.hidden
                        draftHiddenServerIDs = []
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        var newBuiltinOrder: [HomeTabType] = []
                        var newServerTabs: [ServerHomeTab] = []
                        var newMixedIDs: [String] = []
                        var seenMixed = Set<String>()
                        for dTab in draftDisplayTabs where seenMixed.insert(dTab.id).inserted {
                            newMixedIDs.append(dTab.id)
                            switch dTab {
                            case let .builtin(b):
                                newBuiltinOrder.append(b)
                            case let .server(s):
                                newServerTabs.append(s)
                            }
                        }
                        appState.settings.homeTabConfig = HomeTabConfiguration(
                            order: newBuiltinOrder,
                            hidden: draftHidden,
                            serverTabs: newServerTabs,
                            hiddenServerTabIDs: draftHiddenServerIDs,
                            mixedOrderIDs: newMixedIDs,
                            didAutoFetchServerTabs: appState.settings.homeTabConfig.didAutoFetchServerTabs
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                draftDisplayTabs = appState.settings.homeTabConfig.allDisplayTabs
                draftHidden = appState.settings.homeTabConfig.hidden
                draftHiddenServerIDs = appState.settings.homeTabConfig.hiddenServerTabIDs
            }
        }
    }

    private func fetchServerTabs() async {
        isFetchingServerTabs = true
        defer { isFetchingServerTabs = false }
        do {
            let fetched = try await API.homeTabChannels()
            var currentServerTabs = draftDisplayTabs.compactMap { item -> ServerHomeTab? in
                if case let .server(s) = item { return s }
                return nil
            }
            let result = HomeTabConfiguration.mergeServerTabs(
                fetched,
                into: &currentServerTabs,
                hiddenIDs: &draftHiddenServerIDs,
                defaultHidden: false
            )
            // Rebuild draftDisplayTabs preserving existing order and appending newly added server tabs
            var updatedDraft: [HomeDisplayTab] = []
            let updatedServerMap = Dictionary(uniqueKeysWithValues: currentServerTabs.map { ($0.id, $0) })
            var seenServerIDs = Set<String>()
            for item in draftDisplayTabs {
                switch item {
                case .builtin:
                    updatedDraft.append(item)
                case let .server(s):
                    if let updated = updatedServerMap[s.id], seenServerIDs.insert(updated.id).inserted {
                        updatedDraft.append(.server(updated))
                    }
                }
            }
            for s in currentServerTabs where seenServerIDs.insert(s.id).inserted {
                updatedDraft.append(.server(s))
            }
            draftDisplayTabs = updatedDraft

            if result.addedCount > 0 && result.updatedCount > 0 {
                appState.showToast("已新增 \(result.addedCount) 个、更新 \(result.updatedCount) 个服务端分类")
            } else if result.addedCount > 0 {
                appState.showToast("已获取 \(result.addedCount) 个新分类并默认选中")
            } else if result.updatedCount > 0 {
                appState.showToast("已更新 \(result.updatedCount) 个服务端分类")
            } else {
                appState.showToast("当前已是最新，无新增或变化")
            }
        } catch {
            _ = await appState.handleAPIError(error)
        }
    }
}

struct RootTabsEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var draftOrder: [RootTab] = []
    @State private var draftHidden: Set<RootTab> = []

    private func isPinned(_ tab: RootTab) -> Bool {
        RootTabConfiguration.requiredTabs.contains(tab)
    }

    private var currentVisibleCount: Int {
        draftOrder.filter { isPinned($0) || !draftHidden.contains($0) }.count
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(draftOrder) { tab in
                        let pinned = isPinned(tab)
                        let isVisible = pinned || !draftHidden.contains(tab)
                        HStack(spacing: 12) {
                            Image(systemName: isVisible ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isVisible ? Color.accentColor : Color.secondary)
                                .onTapGesture {
                                    guard !pinned else { return }
                                    if draftHidden.contains(tab) {
                                        guard currentVisibleCount < RootTabConfiguration.maxVisibleCount else {
                                            appState.showToast("底部栏最多只能同时选择 5 个入口")
                                            return
                                        }
                                        draftHidden.remove(tab)
                                    } else {
                                        draftHidden.insert(tab)
                                    }
                                }
                            Label(tab.title, systemImage: tab.systemImage)
                            Spacer()
                            if pinned {
                                Text("必选固定")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onMove { indices, newOffset in
                        draftOrder.move(fromOffsets: indices, toOffset: newOffset)
                    }
                } header: {
                    Text("最多选择 5 项（当前已选 \(currentVisibleCount)/\(RootTabConfiguration.maxVisibleCount)），首页/我的为必选；拖动右侧手柄调整顺序")
                }

                Section {
                    Button("恢复默认底部栏布局") {
                        let def = RootTabConfiguration()
                        draftOrder = def.order
                        draftHidden = def.hidden
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        appState.settings.rootTabConfig = RootTabConfiguration(order: draftOrder, hidden: draftHidden)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                draftOrder = appState.settings.rootTabConfig.order
                draftHidden = appState.settings.rootTabConfig.hidden
            }
        }
    }
}

@MainActor
@Observable
private final class HomeFabState {
    var isCollapsed = false
    var isWheelEdgeMinimized = !SettingsStore.isAutoExpandCategoryWheelEnabled
    @ObservationIgnored
    var offsetsByPageID: [String: CGFloat] = [:]
    @ObservationIgnored
    private var isAtBottomByPageID: [String: Bool] = [:]
    @ObservationIgnored
    private var manualWheelExpandFloorByPageID: [String: CGFloat] = [:]
    @ObservationIgnored
    private var autoExpandWheelOnScroll = SettingsStore.isAutoExpandCategoryWheelEnabled

    func syncAutoExpandWheel(_ enabled: Bool, activePageID: String) {
        guard autoExpandWheelOnScroll != enabled else { return }
        autoExpandWheelOnScroll = enabled
        if enabled {
            syncForActivePage(pageID: activePageID)
        } else {
            manualWheelExpandFloorByPageID.removeAll()
            if !isWheelEdgeMinimized {
                isWheelEdgeMinimized = true
            }
        }
    }

    func recordScroll(
        pageID: String,
        oldOffset: CGFloat,
        newOffset: CGFloat,
        isAtBottom: Bool = false,
        isActivePage: Bool
    ) {
        offsetsByPageID[pageID] = newOffset
        isAtBottomByPageID[pageID] = isAtBottom
        guard isActivePage else { return }
        let delta = newOffset - oldOffset
        if newOffset <= 12 {
            if isCollapsed { isCollapsed = false }
        } else if (delta > 2 && newOffset > 40) || (newOffset > 80 && delta >= 0) {
            if !isCollapsed { isCollapsed = true }
        }

        if newOffset <= 18 || isAtBottom {
            if autoExpandWheelOnScroll {
                manualWheelExpandFloorByPageID[pageID] = (isAtBottom && newOffset > 18) ? newOffset : nil
                if isWheelEdgeMinimized { isWheelEdgeMinimized = false }
            } else if !isWheelEdgeMinimized {
                let nextFloor = (isAtBottom && newOffset > 18) ? newOffset : 0
                manualWheelExpandFloorByPageID[pageID] = min(manualWheelExpandFloorByPageID[pageID] ?? nextFloor, nextFloor)
            }
        } else if delta > 0 {
            let canMinimizeFromFloor = manualWheelExpandFloorByPageID[pageID].map { newOffset >= $0 + 28 }
                ?? (autoExpandWheelOnScroll ? (newOffset > 44 && delta > 2) : true)
            if canMinimizeFromFloor {
                manualWheelExpandFloorByPageID[pageID] = nil
                if !isWheelEdgeMinimized { isWheelEdgeMinimized = true }
            }
        } else if delta < 0 {
            if !isWheelEdgeMinimized, let floor = manualWheelExpandFloorByPageID[pageID] {
                manualWheelExpandFloorByPageID[pageID] = min(floor, newOffset)
            }
        }
    }

    func syncForActivePage(pageID: String) {
        let currentOffset = offsetsByPageID[pageID] ?? 0
        let atBottom = isAtBottomByPageID[pageID] ?? false
        let shouldCollapse = currentOffset > 40
        if isCollapsed != shouldCollapse {
            isCollapsed = shouldCollapse
        }
        if autoExpandWheelOnScroll {
            let shouldMinimizeWheel = (currentOffset > 60) && !atBottom
            if isWheelEdgeMinimized != shouldMinimizeWheel {
                isWheelEdgeMinimized = shouldMinimizeWheel
            }
            if atBottom && currentOffset > 18 {
                manualWheelExpandFloorByPageID[pageID] = currentOffset
            }
        } else if !isWheelEdgeMinimized {
            manualWheelExpandFloorByPageID[pageID] = currentOffset
        }
    }

    func expandForScrollToTop(pageID: String) {
        offsetsByPageID[pageID] = 0
        isAtBottomByPageID[pageID] = false
        if isCollapsed {
            isCollapsed = false
        }
        if autoExpandWheelOnScroll {
            manualWheelExpandFloorByPageID[pageID] = nil
            if isWheelEdgeMinimized {
                isWheelEdgeMinimized = false
            }
        } else {
            manualWheelExpandFloorByPageID[pageID] = isWheelEdgeMinimized ? nil : 0
        }
    }

    func expandWheel(pageID: String) {
        manualWheelExpandFloorByPageID[pageID] = offsetsByPageID[pageID] ?? 0
        if isWheelEdgeMinimized {
            isWheelEdgeMinimized = false
        }
    }

    func minimizeWheel(pageID: String) {
        manualWheelExpandFloorByPageID[pageID] = nil
        if !isWheelEdgeMinimized {
            isWheelEdgeMinimized = true
        }
    }
}

extension HomeView {
    private func currentHomePublishMode(for displayTab: HomeDisplayTab) -> ComposeMode {
        switch displayTab {
        case let .builtin(tab):
            let sub = viewModel.selectedSubCategoryByTab[tab]
            if let ctx = ComposeContextResolver.forHomeTab(tab: tab, selectedSubCategory: sub) {
                return .contextualFeed(ctx)
            }
            return .newFeed
        case let .server(sTab):
            if let ctx = ComposeContextResolver.forPage(
                link: sTab.url,
                pageTitle: sTab.title,
                activeTab: nil,
                metadata: nil
            ) {
                return .contextualFeed(ctx)
            }
            return .newFeed
        }
    }
}




/// Non-observed pager geometry box (build21 scroll-lag fix).
@MainActor
private final class HomePagerBox {
    var offsetX: CGFloat = 0
    var containerWidth: CGFloat = 0
    var lastSettledWidth: CGFloat = 0 // build67 resize detection
    var alignGeneration: Int = 0 // build68: stale task must not clear new pending
}

/// Card-column probe geometry: x/width only, stable while scrolling.
private struct HomeProbeColumnGeometry: Equatable {
    let x: CGFloat
    let width: CGFloat
}
