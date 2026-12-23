import CoolapkKit
import SwiftUI
import UIKit

public struct FollowView: View {
    public let showsBackButton: Bool

    @Environment(AppState.self) private var appState
    @Environment(\.c001TrailingSafeInset) private var trailingSafeInset
    @Environment(\.c001UsableWidth) private var usableWidth
    @Environment(\.c001TopSafeInset) private var topSafeInset
    @Environment(\.c001ContainerTopInset) private var containerTopInset // build55 iPad top rule
    private var railInset: CGFloat { C001LayoutForm.railAvoidance(trailingInset: trailingSafeInset) }
    private var contentLeadingPad: CGFloat { C001LayoutForm.leadingContentPad(usableWidth: usableWidth, trailingInset: trailingSafeInset) }
    private var contentTrailingPad: CGFloat { C001LayoutForm.trailingContentPad(usableWidth: usableWidth, trailingInset: trailingSafeInset) }
    @State private var viewModel = FollowViewModel()
    @State private var scrolledSegment: FollowSegment? = .all
    @State private var pagerAligner = HorizontalPagerAligner<FollowSegment>() // build67

    public init(showsBackButton: Bool = false) {
        self.showsBackButton = showsBackButton
    }

    public var body: some View {
        let allSegs = FollowSegment.allCases
        let activeSegIdx = allSegs.firstIndex(of: viewModel.segment) ?? 0
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(allSegs.enumerated()), id: \.element.id) { segIdx, seg in
                        Group {
                            if abs(segIdx - activeSegIdx) <= 1 {
                                FollowSegmentPageView(viewModel: viewModel, seg: seg, trailingRailInset: contentTrailingPad, leadingExtra: contentLeadingPad, railInset: railInset, topSpacerHeight: C001LayoutForm.topContentOpening(topSafeInset: topSafeInset, containerTopInset: containerTopInset))
                            } else {
                                Color.clear
                            }
                        }
                        .containerRelativeFrame(.horizontal)
                        .frame(maxHeight: .infinity)
                        .id(seg)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrolledSegment)
            .c001PagerResizeRealign(aligner: pagerAligner, ids: allSegs, active: viewModel.segment, scrolled: $scrolledSegment)
            .clipped()
            .ignoresSafeArea(.container, edges: railInset > 0 ? [.top, .trailing, .bottom] : [.top, .bottom]) // content to top/bottom edge, no bands (build44)
            .c001PageBackground()
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar) // no nav band, like Home/Profile (build44)
            .c001MinimalBackButton(isActive: showsBackButton)
            // Floating capsule strip like Home/Messages (build47):
            // as a topBarLeading toolbar item pinned horizontalOnly
            // it vanished in inner portrait (toolbar overflow) and
            // sat at half width in landscape (toolbar budget), with
            // content sliding under it. Independent overlay strip:
            // landscape full width 20/20, portrait below the top
            // safe area, content spacer sized from its bottom.
            .c001TopGradientFrost(height: C001LayoutForm.topFrostHeight(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingSafeInset)) // build48: to capsule bottom
            .overlay(alignment: .top) {
                ToolbarCategoryStrip(
                    items: FollowSegment.allCases,
                    selection: viewModel.segment,
                    titleProvider: { $0.rawValue },
                    maxWidth: max(120, C001LayoutForm.stripWidth(usableWidth: usableWidth, trailingInset: trailingSafeInset) - 4),
                    onSelect: { seg in
                        withAnimation(.snappy(duration: 0.24)) {
                            viewModel.segment = seg
                        }
                    },
                    onReselect: { seg in
                        withAnimation(.snappy) {
                            proxy.scrollTo("follow-top-\(seg.rawValue)", anchor: .top)
                        }
                    }
                )
                .frame(height: 38, alignment: .leading)
                .c001CapsuleGlass()
                .frame(width: usableWidth, alignment: .center)
                .offset(x: (C001LayoutForm.stripLeadingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset) - C001LayoutForm.stripTrailingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset)) / 2)
                .modifier(C001LayoutForm.CapsuleTopAnchorModifier(topSafeInset: topSafeInset, pushed: showsBackButton)) // build71: measured-origin anchor
            }
            .toolbarVisibility(UIDevice.current.userInterfaceIdiom == .pad && !showsBackButton ? .hidden : .automatic, for: .navigationBar) // build61 iPad overlay
            .overlay(alignment: .top) { if UIDevice.current.userInterfaceIdiom == .pad && !showsBackButton { ipadTopRowButtons } }
            .toolbar {
                if UIDevice.current.userInterfaceIdiom != .pad || showsBackButton {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.push(.localFollowList())
                    } label: {
                        Label("关注名单", systemImage: "person.badge.shield.checkmark")
                    }
                }
                }
            }
            .onChange(of: scrolledSegment) { _, newSeg in
                guard !pagerAligner.shouldIgnoreScrolledChange(newSeg) else { return }
                if let newSeg, newSeg != viewModel.segment {
                    viewModel.segment = newSeg
                }
            }
            .onChange(of: viewModel.segment) { _, newSeg in
                if scrolledSegment != newSeg, pagerAligner.pendingTabID == nil {
                    withAnimation(.snappy(duration: 0.24)) {
                        scrolledSegment = newSeg
                    }
                }
            }
            .task(id: "\(appState.isSessionBootstrapped)|\(appState.sessionVersion)|\(appState.settings.enableCloudFollowLoad)|\(viewModel.segment.rawValue)") {
                guard appState.isSessionBootstrapped else { return }
                await viewModel.loadInitial(segment: viewModel.segment, appState: appState)
            }
            .onChange(of: appState.followDoubleTapTrigger) { _, _ in
                withAnimation(.snappy) {
                    proxy.scrollTo("follow-top-\(viewModel.segment.rawValue)", anchor: .top)
                }
                Task {
                    await viewModel.loadInitial(segment: viewModel.segment, appState: appState, force: true)
                }
            }
        }
    }


}

extension FollowView {
    // build61 iPad: same custom tab-bar-row overlay as Home.
    fileprivate var ipadTopRowButtons: some View {
        HStack(spacing: 12) {
            Spacer()
            Button { appState.push(.localFollowList()) } label: {
                Image(systemName: "person.badge.shield.checkmark")
                    .frame(width: 44, height: 44)
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("关注名单")
        }
        .padding(.horizontal, 14)
        .offset(y: -60)
    }
}

public struct FollowSegmentPageView: View {
    @Environment(AppState.self) private var appState
    let viewModel: FollowViewModel
    let seg: FollowSegment
    var trailingRailInset: CGFloat = 0
    /// Leading scroll-content pad (central leadingContentPad:
    /// outer 2 / portrait 4 / landscape 89; card margins
    /// 14/16/101 with the 12pt row inset).
    var leadingExtra: CGFloat = 0
    var railInset: CGFloat = 0
    /// Opening offset inside scroll content (home passes 58 so content
    /// scrolls under the floating capsule; standalone follow tab keeps 8).
    var topSpacerHeight: CGFloat = 8
    var isActivePage: Bool = true
    var onScrollMetrics: ((VerticalScrollMetrics, VerticalScrollMetrics) -> Void)? = nil
    var onScrollDelta: ((CGFloat, CGFloat) -> Void)? = nil

    public init(
        viewModel: FollowViewModel,
        seg: FollowSegment,
        trailingRailInset: CGFloat = 0,
        leadingExtra: CGFloat = 0,
        railInset: CGFloat = 0,
        topSpacerHeight: CGFloat = 8,
        isActivePage: Bool = true,
        onScrollMetrics: ((VerticalScrollMetrics, VerticalScrollMetrics) -> Void)? = nil,
        onScrollDelta: ((CGFloat, CGFloat) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.seg = seg
        self.trailingRailInset = trailingRailInset
        self.leadingExtra = leadingExtra
        self.railInset = railInset
        self.topSpacerHeight = topSpacerHeight
        self.isActivePage = isActivePage
        self.onScrollMetrics = onScrollMetrics
        self.onScrollDelta = onScrollDelta
    }

    public var body: some View {
        let segRows = viewModel.rowsBySegment[seg] ?? []
        let segLoading = viewModel.loadingSegments.contains(seg)
        let segHasLoaded = viewModel.loadedSegments.contains(seg)
        let segLoadingMore = viewModel.loadingMoreSegments.contains(seg)
        let segError = viewModel.errorBySegment[seg]

        if !appState.accounts.isLoggedIn && seg.requiresCloudLogin {
            ContentUnavailableView {
                Label("需要登录酷安账号", systemImage: "person.crop.circle.badge.exclamationmark")
            } description: {
                Text("登录后可查看已关注的\(seg.rawValue)；游客模式可切换到“全部”“关注用户”或“本机关注”浏览本地关注动态。")
            } actions: {
                Button("立即登录") { appState.showLoginSheet = true }
                    .buttonStyle(.borderedProminent)
            }
        } else if appState.accounts.isLoggedIn && !appState.settings.enableCloudFollowLoad && seg.requiresCloudLogin {
            ContentUnavailableView {
                Label("已关闭云端关注读取", systemImage: "eye.slash")
            } description: {
                Text("当前已在防风控设置中关闭“加载云端关注列表与动态”，开启后即可加载已关注的\(seg.rawValue)。")
            } actions: {
                Button("开启云端关注读取") {
                    appState.settings.enableCloudFollowLoad = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else if segLoading && segRows.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let segError, segRows.isEmpty {
            ContentUnavailableView {
                Label("加载失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(segError)
            } actions: {
                Button("重试") { Task { await viewModel.loadInitial(segment: seg, appState: appState, force: true) } }
                    .buttonStyle(.borderedProminent)
            }
        } else if !segHasLoaded && segRows.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if segRows.isEmpty {
            ContentUnavailableView {
                Label("暂无\(seg.rawValue)内容", systemImage: emptyIcon(for: seg))
            } description: {
                Text(emptyDescription(for: seg))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: topSpacerHeight).id("follow-top-\(seg.rawValue)")
                    LazyVStack(spacing: 10) {
                        ForEach(Array(segRows.enumerated()), id: \.element.id) { index, row in
                            HomeRowRenderer(row: row)
                                .onAppear {
                                    ImagePipeline.shared.preheatRows(segRows, from: index)
                                    if index >= segRows.count - 8 {
                                        Task { await viewModel.loadMore(segment: seg, appState: appState) }
                                    }
                                }
                        }

                        if segLoadingMore {
                            ProgressView()
                                .padding(.vertical, 16)
                        }
                    }
                    .padding(.bottom, 16) // build49: extra top 2 deleted
                }
                .padding(.leading, leadingExtra) // central leadingContentPad, same口径 as Home (build44)
                .padding(.trailing, trailingRailInset)
                .background {
                    ActiveContentScrollViewBinder(isActive: isActivePage)
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                }
            }
            .onScrollGeometryChange(for: VerticalScrollMetrics.self) { geo in
                VerticalScrollMetrics(geometry: geo)
            } action: { oldMetrics, newMetrics in
                onScrollMetrics?(oldMetrics, newMetrics)
                onScrollDelta?(oldMetrics.offset, newMetrics.offset)
            }
            .ignoresSafeArea(.container, edges: railInset > 0 ? [.top, .trailing, .bottom] : [.top, .bottom])
            .contentMargins(.trailing, 0, for: .scrollIndicators) // scrollbar at screen right edge (build44)
            .refreshable {
                await viewModel.loadInitial(segment: seg, appState: appState, force: true)
            }
            .scrollEdgeEffectHidden(true, for: .top) // build79 explicit frost only // gradient frosted above capsule, same as home feeds (build24)
        }
    }

    private func emptyIcon(for seg: FollowSegment) -> String {
        switch seg {
        case .all, .users: return "person.2"
        case .topics: return "number"
        case .forums: return "rectangle.stack"
        case .products: return "iphone"
        case .apps: return "app.badge.checkmark"
        case .dyh: return "newspaper"
        case .collections: return "folder.badge.person.crop"
        case .local: return "person.badge.shield.checkmark"
        }
    }

    private func emptyDescription(for seg: FollowSegment) -> String {
        switch seg {
        case .local:
            return "可在用户主页点击或长按关注按钮添加到本机关注。"
        case .users:
            return appState.accounts.isLoggedIn ? "暂未关注任何酷友，或所关注用户暂无最新动态。" : "登录后可查看关注的酷友动态。"
        case .topics:
            return "暂未关注任何话题，关注感兴趣的话题即可在这里查看。"
        case .forums:
            return "暂未关注任何板块，关注感兴趣的板块即可在这里查看。"
        case .products:
            return "暂未关注任何数码设备或机型吧。"
        case .apps:
            return "暂未关注任何应用或板块。"
        case .dyh:
            return "暂未订阅任何看看号。"
        case .collections:
            return "暂无已创建或关注的云端收藏夹。"
        case .all:
            return "关注更多酷友、话题或数码机型即可在这里查看最新动态。"
        }
    }
}
