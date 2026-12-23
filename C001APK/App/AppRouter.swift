import CoolapkKit
import Foundation
import SwiftUI
import UIKit

private struct ZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

private struct SuppressMediaTapKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

public typealias MediaOpenAction = @MainActor @Sendable ([FeedMedia], Int, String?) -> Void

private struct MediaOpenActionKey: EnvironmentKey {
    static let defaultValue: MediaOpenAction? = nil
}

private struct OledPureBlackKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct ZoomTransitionEnabledKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

public extension EnvironmentValues {
    var zoomNamespace: Namespace.ID? {
        get { self[ZoomNamespaceKey.self] }
        set { self[ZoomNamespaceKey.self] = newValue }
    }

    var suppressMediaTap: Bool {
        get { self[SuppressMediaTapKey.self] }
        set { self[SuppressMediaTapKey.self] = newValue }
    }

    var mediaOpenAction: MediaOpenAction? {
        get { self[MediaOpenActionKey.self] }
        set { self[MediaOpenActionKey.self] = newValue }
    }

    var oledPureBlack: Bool {
        get { self[OledPureBlackKey.self] }
        set { self[OledPureBlackKey.self] = newValue }
    }

    /// Zoom transition setting (build44, default off). Every zoom
    /// source/destination helper reads this one truth, so the
    /// setting covers all routes, cards, media and video.
    var c001ZoomTransitionEnabled: Bool {
        get { self[ZoomTransitionEnabledKey.self] }
        set { self[ZoomTransitionEnabledKey.self] = newValue }
    }
}

public struct C001PageBackgroundModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.oledPureBlack) private var oledPureBlack

    public func body(content: Content) -> some View {
        let bg: Color = (colorScheme == .dark && oledPureBlack)
            ? .black
            : Color(.systemGroupedBackground)
        content.background(bg.ignoresSafeArea())
    }
}

public struct C001CardStyleModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public func body(content: Content) -> some View {
        content
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.05),
                        lineWidth: 0.6
                    )
            }
    }
}

public struct C001NestedSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public func body(content: Content) -> some View {
        content
            .background(
                Color(.tertiarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.04),
                        lineWidth: 0.5
                    )
            }
    }
}

public extension ToolbarContent {
    /// Duo vertical bar (iOS 27.1, HIG Designing for iPhone Duo):
    /// the system only moves symbol toolbar items into the side
    /// rail; custom-view items stay in the horizontal top bar
    /// unless marked verticalPreferred -- the likely root cause
    /// of the home avatar occasionally landing at the top
    /// (build44 audit). Deployment target is 26.1, so guard.
    @ViewBuilder
    func c001VerticalPreferred() -> some ToolbarContent {
        if #available(iOS 27.1, *), UIDevice.current.userInterfaceIdiom != .pad { // build56: verticalPreferred may force a second toolbar row on iPad top tab bar
            self.axisBehavior(.verticalPreferred)
        } else {
            self
        }
    }

    /// Category strips / collapsed entity pill are horizontal
    /// top-bar content by design; pin them there so the system
    /// never tries to move them into the rail.
    @ViewBuilder
    func c001HorizontalOnly() -> some ToolbarContent {
        if #available(iOS 27.1, *), UIDevice.current.userInterfaceIdiom != .pad { // build56: verticalPreferred may force a second toolbar row on iPad top tab bar
            self.axisBehavior(.horizontalOnly)
        } else {
            self
        }
    }
}

/// Zoom source gated by the user setting (build44): off = no
/// matched source registered at all, plain system transition.
private struct C001ZoomSourceModifier: ViewModifier {
    let id: String?
    let namespace: Namespace.ID?
    let cornerRadius: CGFloat?
    let capsule: Bool
    @Environment(\.c001ZoomTransitionEnabled) private var zoomEnabled

    @ViewBuilder
    func body(content: Content) -> some View {
        if zoomEnabled, let id, let namespace {
            if capsule {
                content
                    .padding(3)
                    .matchedTransitionSource(id: id, in: namespace)
                    .padding(-3)
            } else if let cornerRadius {
                content.matchedTransitionSource(id: id, in: namespace) { configuration in
                    configuration
                        .background(Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }
            } else {
                content.matchedTransitionSource(id: id, in: namespace)
            }
        } else {
            content
        }
    }
}

private struct C001ZoomTransitionModifier: ViewModifier {
    let sourceID: String?
    let namespace: Namespace.ID?
    @Environment(\.c001ZoomTransitionEnabled) private var zoomEnabled

    @ViewBuilder
    func body(content: Content) -> some View {
        if zoomEnabled, let sourceID, let namespace {
            content.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            content
        }
    }
}

public extension View {
    func applyZoomSource(id: String?, in namespace: Namespace.ID?, cornerRadius: CGFloat? = nil) -> some View {
        modifier(C001ZoomSourceModifier(id: id, namespace: namespace, cornerRadius: cornerRadius, capsule: false))
    }

    func applyZoomCapsuleSource(id: String?, in namespace: Namespace.ID?) -> some View {
        modifier(C001ZoomSourceModifier(id: id, namespace: namespace, cornerRadius: nil, capsule: true))
    }

    func applyZoomTransition(sourceID: String?, in namespace: Namespace.ID?) -> some View {
        modifier(C001ZoomTransitionModifier(sourceID: sourceID, namespace: namespace))
    }

    func c001CardStyle(cornerRadius: CGFloat = 16) -> some View {
        modifier(C001CardStyleModifier(cornerRadius: cornerRadius))
    }

    func c001NestedSurface(cornerRadius: CGFloat = 12) -> some View {
        modifier(C001NestedSurfaceModifier(cornerRadius: cornerRadius))
    }

    func c001PageBackground() -> some View {
        modifier(C001PageBackgroundModifier())
    }

    /// Top info/user card on secondary pages: same column as the post
    /// cards below (750 landscape 97/20, 368 outer 14/0, 637 inner
    /// portrait). The overlay strip stays full usable width; only the
    /// header card is columned (build23: header spanned full width).
    func c001HeaderCardColumn(usableWidth: CGFloat, trailingInset: CGFloat) -> some View {
        // Overlay itself sits inside the safe area (only the pager
        // ignores the trailing inset), so column margins directly:
        // landscape 97/20 -> 750, outer 14/0 -> 368 (build35),
        // portrait 16/16 -> 637. Adding the rail inset again
        // double-deducted it and left the header card narrower than
        // the cards below (build24 screenshot).
        return padding(.leading, C001LayoutForm.contentLeadingMargin(usableWidth: usableWidth, trailingInset: trailingInset))
            .padding(.trailing, C001LayoutForm.contentTrailingMargin(usableWidth: usableWidth, trailingInset: trailingInset))
    }

    /// Explicit top gradient frost overlay, one口径 home + secondary
    /// (build27): full window width incl. Duo right rail, tint follows
    /// appearance (black night / white day), content frosts under it.
    func c001TopGradientFrost(height: CGFloat) -> some View {
        overlay(alignment: .top) {
            C001TopGradientFrost(height: height)
        }
    }

    /// frost=false for pages whose floating top strip lives inside the
    /// page (home capsule, PageFeed strip, pinned entity strip): the
    /// frost overlay applied out here sits ABOVE the whole page, so it
    /// blurred the capsule itself (build28 report). Those pages apply
    /// c001TopGradientFrost inside, below their strip overlay.
    @ViewBuilder
    func c001NativeTopBar(frost: Bool = true, frostHeight: CGFloat? = nil) -> some View {
        let base = self.scrollEdgeEffectStyle(.soft, for: .top)
            // No bottom edge darkening under the floating tab bar:
            // content extends to the screen bottom and the system
            // bottom scroll edge read as a black bar on inner
            // portrait (build24 regression report).
            .scrollEdgeEffectHidden(true, for: .bottom)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        if frost {
            // All scroll pages get the top gradient frost (user定版
            // build27), one central口径 instead of per-page layers.
            // Height per form (build28): top safe inset + nav row 44
            // + gradient tail 44. Fixed 170 was right only for inner
            // portrait; outer/landscape (top safe 0) get 88.
            base.modifier(C001CentralTopFrostModifier(heightOverride: frostHeight))
        } else {
            base
        }
    }

    /// build40: no navigation titles anywhere (user定版 — tab bar +
    /// floating capsule already say where you are; a title only
    /// duplicated them and cost a whole shrink/fade/background-restore
    /// mechanism). No empty-title placeholders either: pages set no
    /// title at all, the bar is just the toolbar-button row, and
    /// secondary pages' floating strip sits directly under it.

    /// Single-column readable width, centered. Nil = the form column
    /// (landscape card 750, inner portrait 637, outer below cap).
    func c001ReadableWidth(_ maxWidth: CGFloat? = nil) -> some View {
        modifier(C001ReadableWidthModifier(maxWidth: maxWidth))
    }
}

private struct C001ReadableWidthModifier: ViewModifier {
    let maxWidth: CGFloat?
    @Environment(\.c001UsableWidth) private var usableWidth
    @Environment(\.c001ReadableWidth) private var readableWidthEnv // build56 invalidation
    @Environment(\.c001TrailingSafeInset) private var trailingSafeInset
    func body(content: Content) -> some View {
        let _ = readableWidthEnv
        // Duo landscape (build35): column shifted right, card right
        // edge 20pt from the safe area, left margin absorbs the rest
        // (97/20, card 750 unchanged) instead of centered 58.5/58.5.
        let leadingExtra = maxWidth == nil
            ? C001LayoutForm.columnLeadingExtra(usableWidth: usableWidth, trailingInset: trailingSafeInset)
            : 0
        let trailingExtra = maxWidth == nil
            ? C001LayoutForm.columnTrailingExtra(usableWidth: usableWidth, trailingInset: trailingSafeInset)
            : 0
        content
            .frame(maxWidth: maxWidth ?? C001LayoutForm.columnWidth(usableWidth: usableWidth), maxHeight: .infinity)
            .padding(.leading, leadingExtra)
            .padding(.trailing, trailingExtra)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: leadingExtra > 0 ? .leading : .center)
    }
}

/// Single layout-form criterion for the whole app, derived only from the
/// safe-area usable width (Duo outer 382 / inner portrait 669 / inner
/// landscape 867 / iPad). Form switches relayout from this one truth.
public enum C001LayoutForm: String, Sendable {
    case compact
    case regular
    case wide

    /// Inner-portrait usable width. Card rows inset 12pt inside the
    /// content pads, so portrait card = 669 - 32 = 637.
    public static let readableColumnWidth: CGFloat = 669

    /// Wide/landscape column (build34, user定版 matching official):
    /// landscape card 750 in the 867 usable width, column 750 + 32 =
    /// 782. Build35: not centered — card right edge 20pt from the
    /// safe area, left margin absorbs the rest (97/20, total width
    /// unchanged). Portrait and outer keep the 669 column truth.
    public static let wideReadableColumnWidth: CGFloat = 782

    /// iPad landscape only (build55 user定版): content wider so
    /// the home icon rows show all 10 icons. Portrait iPad
    /// (usable <= 1032) and Duo forms unchanged; landscape
    /// usable >= 1133. Column cap 1012 = card 980, margins
    /// 16/16 at the cap, centered extras absorb the rest.
    public static func isPadLandscape(usableWidth: CGFloat) -> Bool {
        isPadIdiom && usableWidth > 1050
    }

    /// Measured system readableContentGuide width (build55
    /// user 17:08: adopt the system page width on iPad
    /// landscape, centered -- not shifted to one side). Set by
    /// the tab-root measurer; 0 until first measured.
    nonisolated(unsafe) public static var measuredReadableWidth: CGFloat = 0

    public static func columnWidth(usableWidth: CGFloat) -> CGFloat {
        if isPadLandscape(usableWidth: usableWidth) {
            // Card = system readable width, column = card + 32,
            // centered extras split evenly (never歪一边).
            if measuredReadableWidth > 0 {
                return min(usableWidth - 32, measuredReadableWidth + 32)
            }
            return min(usableWidth - 32, 1012)
        }
        return C001LayoutForm(usableWidth: usableWidth) == .wide
            ? wideReadableColumnWidth
            : readableColumnWidth
    }

    /// Home deck row width (build61): the banner/sections stage
    /// must equal the feed card width below it in every form.
    /// Derived from the same column extras as the cards -- iPad
    /// portrait usable 756 -> deck 756 (stage/card 724, was the
    /// Duo 669 column cap making the banner narrow), iPad
    /// landscape 1158 -> 928 (stage/card 896), Duo portrait 669,
    /// landscape 782, outer 382. No measured cache: the width is
    /// a pure function of the current usable width, so it cannot
    /// drift across rotation/tab switches.
    public static func deckWidth(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        guard usableWidth > 0 else { return readableColumnWidth }
        return max(180, usableWidth
            - columnLeadingExtra(usableWidth: usableWidth, trailingInset: trailingInset)
            - columnTrailingExtra(usableWidth: usableWidth, trailingInset: trailingInset))
    }

    /// Deck stage width = feed card width (build63: iPad landscape
    /// stage was column 928 vs card 896). Non-rail: column - 32
    /// (iPad landscape 896, portrait 724, Duo portrait 637,
    /// landscape 750). Outer rail keeps stage 360 (382 - 11 - 11).
    public static func deckStageWidth(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        let deck = deckWidth(usableWidth: usableWidth, trailingInset: trailingInset)
        return railAvoidance(trailingInset: trailingInset) > 0 && usableWidth < columnWidth(usableWidth: usableWidth)
            ? max(180, deck - 22)
            : max(180, deck - 32)
    }

    /// Duo landscape only (wide + right rail): asymmetric column
    /// extras. Trailing extra 4 puts the card right margin at
    /// 16 + 4 = 20 from the safe area; leading extra takes the
    /// remainder (867: 81, card left margin 97). iPad wide without
    /// a rail stays centered (extras split evenly).
    public static func columnLeadingExtra(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        guard C001LayoutForm(usableWidth: usableWidth) == .wide else { return 0 }
        let total = max(0, usableWidth - columnWidth(usableWidth: usableWidth))
        return railAvoidance(trailingInset: trailingInset) > 0 ? total : total / 2 // build39: content right 4 (101/16), capsule strip margins unchanged
    }

    public static func columnTrailingExtra(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        guard C001LayoutForm(usableWidth: usableWidth) == .wide else { return 0 }
        let total = max(0, usableWidth - columnWidth(usableWidth: usableWidth))
        return railAvoidance(trailingInset: trailingInset) > 0 ? 0 : total / 2
    }

    /// Content trailing avoidance for the Duo right rail: full rail inset
    /// minus 5pt (user: default right safe-area gap a touch too wide,
    /// shrink 4-6pt). Scroll frames still extend to the screen edge, so
    /// indicators stay at the edge; only content moves 5pt right.
    public static func railAvoidance(trailingInset: CGFloat) -> CGFloat {
        trailingInset >= 60 ? trailingInset - 5 : 0
    }

    /// Card left-edge margin: Duo landscape 97 (card 750, right
    /// margin 20, build35), inner portrait 16 (637), outer rail
    /// form 14 (build35 user定版, was 10/4 in build34).
    public static func contentLeadingMargin(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        if C001LayoutForm(usableWidth: usableWidth) == .wide {
            return 16 + columnLeadingExtra(usableWidth: usableWidth, trailingInset: trailingInset)
        }
        return railAvoidance(trailingInset: trailingInset) > 0 ? 14 : 16
    }

    /// Card right-edge margin from the usable-area right edge:
    /// Duo landscape 20 (build35), inner portrait 16, outer rail
    /// form 0 (build35).
    public static func contentTrailingMargin(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        if C001LayoutForm(usableWidth: usableWidth) == .wide {
            return 16 + columnTrailingExtra(usableWidth: usableWidth, trailingInset: trailingInset)
        }
        return railAvoidance(trailingInset: trailingInset) > 0 ? 0 : 16
    }

    /// Leading scroll-content pad: card rows inset 12pt inside it, so
    /// pad = card margin - 12 (landscape 85, portrait 4, outer 2).
    public static func leadingContentPad(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        contentLeadingMargin(usableWidth: usableWidth, trailingInset: trailingInset) - 12
    }

    /// Top capsule strip margins. Duo landscape (wide + right rail,
    /// build36 user定版): the top capsule is full width, only the
    /// system minimum margin 20 each side of the usable area
    /// (867: glass 827, margins 20/20), no longer tied to the
    /// 750 card column (97/20). Other forms keep card column
    /// margins (outer 14/0, inner portrait 16/16; iPad wide
    /// without a rail keeps the centered column margins).
    public static func stripLeadingMargin(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        if C001LayoutForm(usableWidth: usableWidth) == .wide,
           railAvoidance(trailingInset: trailingInset) > 0 {
            return 20
        }
        return contentLeadingMargin(usableWidth: usableWidth, trailingInset: trailingInset)
    }

    public static func stripTrailingMargin(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        if C001LayoutForm(usableWidth: usableWidth) == .wide,
           railAvoidance(trailingInset: trailingInset) > 0 {
            return 20
        }
        return contentTrailingMargin(usableWidth: usableWidth, trailingInset: trailingInset)
    }

    public static func stripWidth(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        max(120, usableWidth
            - stripLeadingMargin(usableWidth: usableWidth, trailingInset: trailingInset)
            - stripTrailingMargin(usableWidth: usableWidth, trailingInset: trailingInset))
    }

    /// Trailing scroll-content pad measured from the window right edge
    /// (scroll frame extends under the rail): rail inset + card right
    /// margin - 12 row inset (landscape 92, portrait 4, outer 72).
    public static func trailingContentPad(usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        trailingInset + contentTrailingMargin(usableWidth: usableWidth, trailingInset: trailingInset) - 12
    }

    // MARK: - Top region rule (build48定版, build49上移1, build50胶囊下恢复间距)
    //
    // One truth for every page's top, replacing per-page seeds:
    // - Capsule pages: capsule glass top offset is 25 in the rail
    //   forms (outer = landscape; build48 up 2pt to 26, build49
    //   up 1pt more) and topSafe + 47 in top-bar forms (inner
    //   portrait capsule top 109, build50 datum -20). Capsule
    //   height 40, so capsule bottom is 65 rail / 149 portrait.
    //   A second category row extends the region by 46 (8 gap
    //   + 38 row): bottom 111 / 195.
    // - Frost (gradient glass) height = region bottom on capsule
    //   pages (to the capsule bottom, or second-row bottom) -- no
    //   extra tail. Content opening = region bottom + 16 normal
    //   card gap (build49 deleted it, content tight under the
    //   capsule looked wrong, build50 restored on capsule pages
    //   only); scrolled content passes under the frost.
    // - No-capsule pages: top blank = the blank above the capsule
    //   (25 rail; top-bar forms use the toolbar-button row bottom
    //   as the datum, Duo portrait topSafe + 24 = 106 build50).
    //   Frost height = that blank, content opening = blank
    //   exactly (25 rail / 106 portrait).
    public static let topCapsuleHeight: CGFloat = 40
    public static let topSecondRowExtension: CGFloat = 46

    /// Capsule glass top (global y) for the form. Duo inner
    /// portrait (topSafe 82, the only topSafe > 70 form) datum
    /// was ~20 too low (build50 user report: extra ~20 below
    /// the capsule and atop no-capsule pages): button-row
    /// reservation 44 -> 24 there. Ordinary iPhone (59) and
    /// iPad (~24) keep the 44 row; rail forms unchanged.
    /// iPad (build55): the top tab bar row is part of the top
    /// region -- with sidebarAdaptable the toolbar buttons share
    /// that row, and the capsule overlay container origin sits
    /// directly under it. That origin is measured at the tab
    /// roots (c001ContainerTopInset), not derived from the
    /// window status inset: build54 applied the ordinary-iPhone
    /// topSafe + 49 formula, so the capsule (overlay, under the
    /// tab + toolbar rows) sat ~60pt below where the content
    /// spacer expected it and overlapped the banner.
    public static var isPadIdiom: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    public static func topCapsuleTop(topSafeInset: CGFloat, containerTopInset: CGFloat = 0) -> CGFloat {
        if isPadIdiom {
            return topSafeInset + 60 // build60: tab bar row bottom (safe+44) + 16 card gap; nav row hidden on iPad roots, buttons overlay tab bar row (custom, system merge never happened cTop150)
        }
        if topSafeInset > 70 { return topSafeInset } // build75: user 02:56 remove the 16 too, capsule top 98->82 flush under nav row bottom (build74 was nav bottom + 16)
        return topSafeInset > 0 ? topSafeInset + 49 : 27 // build54: capsule whole down 1 more (rail top 26->27, cumulative +2)
    }

    /// Top region bottom: capsule bottom, extended to the
    /// second-row bottom when a second category row shows.
    public static func topRegionBottom(topSafeInset: CGFloat, containerTopInset: CGFloat = 0, hasSecondRow: Bool = false) -> CGFloat {
        topCapsuleTop(topSafeInset: topSafeInset, containerTopInset: containerTopInset) + topCapsuleHeight
            + (hasSecondRow ? topSecondRowExtension : 0)
    }

    /// iPad / ordinary iPhone (build48追加): top safe area is
    /// enough -- no frost gradient, no extra top blank. Duo inner
    /// portrait is NOT this: usable 669 with topSafe 82 (regular
    /// form) keeps the Duo rule. Ordinary iPhone portrait is
    /// compact usable (<500) with a top safe inset; ordinary
    /// landscape has side insets <60 (Duo rail is 84). iPad by
    /// idiom in every form.
    public static func isSafeAreaTopDevice(topSafeInset: CGFloat, usableWidth: CGFloat, trailingInset: CGFloat) -> Bool {
        if isPadIdiom { return true }
        if topSafeInset > 0, usableWidth > 0, usableWidth < 500 { return true }
        if topSafeInset == 0, trailingInset > 0, trailingInset < 60 { return true }
        return false
    }

    /// Frost height on capsule pages = region bottom (build48:
    /// no +44 tail). iPad / ordinary iPhone: no frost at all.
    public static func topFrostHeight(topSafeInset: CGFloat, usableWidth: CGFloat = 0, trailingInset: CGFloat = 0, hasSecondRow: Bool = false) -> CGFloat {
        if isSafeAreaTopDevice(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingInset) { return 0 }
        return topRegionBottom(topSafeInset: topSafeInset, hasSecondRow: hasSecondRow)
    }

    /// Content opening on capsule pages = region bottom + 16
    /// normal card gap (build50; no-capsule pages stay tight
    /// under the blank, see topContentMargin).
    public static func topContentOpening(topSafeInset: CGFloat, containerTopInset: CGFloat = 0, hasSecondRow: Bool = false) -> CGFloat {
        topRegionBottom(topSafeInset: topSafeInset, containerTopInset: containerTopInset, hasSecondRow: hasSecondRow) + 16
    }

    /// No-capsule top blank = blank above the capsule; top-bar
    /// forms datum is the toolbar-button row bottom.
    public static func topBlankHeight(topSafeInset: CGFloat, containerTopInset: CGFloat = 0) -> CGFloat {
        // iPad: blank = measured top-bar bottom (tab bar row)
        // + card gap (build55 user 17:05: profile top margin
        // follows the same iPad rule as home).
        if isPadIdiom {
            return topSafeInset + 60 // build60: same iPad datum as capsule top
        }
        if topSafeInset > 70 { return topSafeInset } // build75: blank above capsule = capsule top 82, same datum
        return topSafeInset > 0 ? topSafeInset + 46 : 27 // build54: blank above capsule +1 more
    }

    /// Frost height on no-capsule pages = the top blank.
    public static func topBlankFrostHeight(topSafeInset: CGFloat, usableWidth: CGFloat = 0, trailingInset: CGFloat = 0) -> CGFloat {
        if isSafeAreaTopDevice(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingInset) { return 0 }
        return topBlankHeight(topSafeInset: topSafeInset)
    }

    /// Top offset from the overlay container origin to the capsule
    /// glass top, ONE truth for floating strips (as padding) and
    /// pinned entity strips (as offset) -- build52 audit: the two
    /// container origins coincide (rail y24, Duo portrait
    /// topSafe + 22), but floating used padding +3 while entity
    /// used offset -3, so entity capsules (topic/product/
    /// collection/user) sat 6pt above home (probe home glass
    /// y27 vs collection ~y21, user screenshots 15:50). Rail
    /// padding 3 -> 1 lands the glass on the rule top 25
    /// (24 + 1); portrait 5 already lands on 109 (104 + 5).
    public static func topCapsuleOverlayPadding(topSafeInset: CGFloat, pushed: Bool = false) -> CGFloat {
        // build61 iPad: root overlay origin 96 (tab bar safe) -> glass
        // 92; pushed pages hide the tab bar, nav row on top, origin
        // 86 -> glass 92. Capsule position unified everywhere.
        if isPadIdiom { return pushed ? 6 : -4 }
        return topSafeInset > 0 ? 7 : 3 // build54: capsule whole down 1 more
    }

    /// build73: capsule top is DETERMINISTIC, not measured.
    /// Builds71-72 anchored by measured overlay origin, but the
    /// origin itself moves without a geometry callback (cold
    /// portrait open: origin 82 vs the usual 104; probe glass
    /// y89 vs rule top 111, and after switching back to 111 the
    /// poster gap stayed sized from the other datum). Every
    /// capsule page in portrait showed it. One truth instead:
    /// pad from the screen top by topCapsuleTop -- the same
    /// formula the content opening spacer and frost derive
    /// from, so capsule bottom + 16 == opening always.
    /// ignoresSafeArea(.top) makes the padding count from the
    /// window top regardless of nav-bar/safe-area origin drift.
    public struct CapsuleTopAnchorModifier: ViewModifier {
        public let topSafeInset: CGFloat
        public let pushed: Bool
        public init(topSafeInset: CGFloat, pushed: Bool = false) {
            self.topSafeInset = topSafeInset
            self.pushed = pushed
        }
        public func body(content: Content) -> some View {
            content
                .padding(.top, C001LayoutForm.topCapsuleTop(topSafeInset: topSafeInset))
                .ignoresSafeArea(.container, edges: .top)
        }
    }

    /// build77: toolbar-strip pages (strip inside the nav row,
    /// e.g. 我的回复) -- content opens below the strip row + 16,
    /// NOT at the no-capsule blank: replies ignored the top safe
    /// area and opened at blank 27 outer while the strip sits
    /// y29-67 (probe navBar y24 h58, strip y29 h38), so the
    /// first card slid under the strip. Rail: strip bottom 67
    /// + 16 = 83 (= capsule opening). Duo portrait: nav row
    /// bottom = topSafe 82, + 16 = 98. iPad pushed: capsule
    /// opening datum kept. Ordinary: safe + 16.
    public static func topToolbarStripOpening(topSafeInset: CGFloat, containerTopInset: CGFloat = 0) -> CGFloat {
        if isPadIdiom { return topContentOpening(topSafeInset: topSafeInset, containerTopInset: containerTopInset) }
        if topSafeInset > 70 { return topSafeInset + 16 }
        return topSafeInset > 0 ? topSafeInset + 16 : 83
    }

    /// build77: frost on toolbar-strip pages runs to the strip
    /// row bottom (opening - 16: 67 rail / 82 portrait), same
    /// sync as capsule pages (frost = capsule bottom). The
    /// central blank frost (27 rail) stopped above the strip.
    public static func topToolbarStripFrostHeight(topSafeInset: CGFloat, usableWidth: CGFloat = 0, trailingInset: CGFloat = 0) -> CGFloat {
        if isSafeAreaTopDevice(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingInset) { return 0 }
        return topToolbarStripOpening(topSafeInset: topSafeInset) - 16
    }

    /// Opening top content margin for no-capsule scroll pages that
    /// ignore the top safe area: the top blank exactly (25 rail /
    /// 126 inner portrait, build49 no card gap). Capsule pages
    /// use topContentOpening for their spacer, must NOT add this.
    public static func topContentMargin(topSafeInset: CGFloat, containerTopInset: CGFloat = 0, usableWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        // iPad: content tight under the measured top-bar bottom
        // (build55; topSafe alone put it under the tab bar row).
        if isPadIdiom {
            return topBlankHeight(topSafeInset: topSafeInset, containerTopInset: containerTopInset)
        }
        // Ordinary iPhone: content tight under the safe area,
        // nothing extra (build48追加, build49 gap deleted).
        if isSafeAreaTopDevice(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingInset) {
            return topSafeInset
        }
        return topBlankHeight(topSafeInset: topSafeInset)
    }

    public init(usableWidth: CGFloat) {
        switch usableWidth {
        case ..<500: self = .compact
        case ..<760: self = .regular
        default: self = .wide
        }
    }
}

private struct C001LayoutFormKey: EnvironmentKey {
    static let defaultValue: C001LayoutForm = .compact
}

public extension EnvironmentValues {
    var c001LayoutForm: C001LayoutForm {
        get { self[C001LayoutFormKey.self] }
        set { self[C001LayoutFormKey.self] = newValue }
    }
}

/// Rail form only: extend a List to the screen edge (scroll indicator at the
/// edge) while rows keep their grouped margin plus the rail width.
public struct C001RailListExpansion: ViewModifier {
    public let railInset: CGFloat
    public let enabled: Bool
    /// Reservation already made above the scroll frame (search
    /// field safeAreaInset 52), deducted so the opening lands on
    /// the central top rule instead of double-counting.
    public let topMarginDeduction: CGFloat
    /// Explicit opening margin instead of the no-capsule rule
    /// (search landing: field bottom + card gap - reservation).
    public let topMarginOverride: CGFloat?
    @Environment(\.c001UsableWidth) private var usableWidth
    @Environment(\.c001TrailingSafeInset) private var trailingSafeInset
    @Environment(\.c001TopSafeInset) private var topSafeInset
    @Environment(\.c001ContainerTopInset) private var containerTopInset
    @Environment(\.c001ReadableWidth) private var readableWidthEnv // build56 invalidation
    public init(railInset: CGFloat, enabled: Bool = true, topMarginDeduction: CGFloat = 0, topMarginOverride: CGFloat? = nil) {
        self.railInset = railInset
        self.enabled = enabled
        self.topMarginDeduction = topMarginDeduction
        self.topMarginOverride = topMarginOverride
    }
    @ViewBuilder
    public func body(content: Content) -> some View {
        if enabled {
            expanded(content)
        } else {
            content
        }
    }
    private func expanded(_ content: Content) -> some View {
        // Section edges = post-card column edges in every form (build22):
        // landscape 97/20 card 750, outer 14/0 card 368 (build35).
        // Trailing margin is measured from the window edge because
        // the list ignores the trailing safe area: rail inset (84)
        // + card right margin, minus the 5pt rail-avoidance already
        // inside railInset, plus 5 back = trailingSafeInset + margin.
        let leading = C001LayoutForm.contentLeadingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset)
        // No-rail forms: trailing margin = central content
        // margin (build55: fixed 16 shifted iPad landscape
        // profile/settings right -- leading was the centered
        // column margin ~100, trailing only 16).
        let trailing = trailingSafeInset > 0
            ? trailingSafeInset + C001LayoutForm.contentTrailingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset)
            : C001LayoutForm.contentTrailingMargin(usableWidth: usableWidth, trailingInset: trailingSafeInset)
        return content
            .ignoresSafeArea(.container, edges: [.top, .trailing, .bottom]) // no top/bottom bands (build44)
            // Opening per top rule: blank exactly (25 rail /
            // 126 portrait), minus any reservation.
            .contentMargins(.top, topMarginOverride ?? max(0, C001LayoutForm.topContentMargin(topSafeInset: topSafeInset, containerTopInset: containerTopInset, usableWidth: usableWidth, trailingInset: trailingSafeInset) - topMarginDeduction), for: .scrollContent)
            .contentMargins(.leading, leading, for: .scrollContent)
            .contentMargins(.trailing, trailing, for: .scrollContent)
            // Indicator at the screen right edge, not inset by the
            // content margins above (我的页滚动条位置不对).
            .contentMargins(.trailing, 0, for: .scrollIndicators)
    }
}

/// Secondary single-scroll pages: scroll view full window width so the
/// scrollbar sits at the screen right edge; content margins keep the
/// content column at usable width (home口径).
public struct C001RailScrollExpansion: ViewModifier {
    public let railInset: CGFloat
    /// Sheets are narrower than the window: keep the old rail-only
    /// margin there instead of the window-derived column pads.
    public let columnPads: Bool
    /// Explicit opening margin instead of the no-capsule blank
    /// (build77 toolbar-strip pages: strip row bottom + 16).
    public let topMarginOverride: CGFloat?
    @Environment(\.c001UsableWidth) private var usableWidth
    @Environment(\.c001TrailingSafeInset) private var trailingSafeInset
    @Environment(\.c001TopSafeInset) private var topSafeInset
    @Environment(\.c001ContainerTopInset) private var containerTopInset
    @Environment(\.c001ReadableWidth) private var readableWidthEnv // build56 invalidation
    public init(railInset: CGFloat, columnPads: Bool = true, topMarginOverride: CGFloat? = nil) {
        self.railInset = railInset
        self.columnPads = columnPads
        self.topMarginOverride = topMarginOverride
    }
    public func body(content: Content) -> some View {
        // Full-window scroll frame (indicator at screen right edge) with
        // the home content pads as scroll-content margins, so cards land
        // on the same column in every form (build24: trailing-only
        // rail margin left secondary cards wider than home cards).
        // Card rows carry 12pt horizontal padding inside these pads.
        let leading = columnPads && usableWidth > 0
            ? C001LayoutForm.leadingContentPad(usableWidth: usableWidth, trailingInset: trailingSafeInset)
            : 0
        let trailing = columnPads && usableWidth > 0
            ? C001LayoutForm.trailingContentPad(usableWidth: usableWidth, trailingInset: trailingSafeInset)
            : railInset
        return content
            // No top/bottom bands (build44). Sheets (columnPads
            // false) keep the top safe area: their own nav bar sits
            // there and the root top inset does not apply inside a
            // sheet (build46).
            .ignoresSafeArea(.container, edges: columnPads
                ? (railInset > 0 ? [.top, .trailing, .bottom] : [.top, .bottom])
                : (railInset > 0 ? [.trailing, .bottom] : [.bottom]))
            // Opening per top rule: blank exactly (25 rail /
            // 126 portrait), minus any reservation.
            .contentMargins(.top, columnPads ? (topMarginOverride ?? C001LayoutForm.topContentMargin(topSafeInset: topSafeInset, containerTopInset: containerTopInset, usableWidth: usableWidth, trailingInset: trailingSafeInset)) : 0, for: .scrollContent)
            .contentMargins(.leading, leading, for: .scrollContent)
            .contentMargins(.trailing, trailing, for: .scrollContent)
            .contentMargins(.trailing, 0, for: .scrollIndicators)
    }
}

private struct C001TrailingSafeInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

public extension EnvironmentValues {
    /// Real trailing safe-area inset measured at the root (Duo right rail = 84,
    /// ordinary iPhone / inner portrait = 0). Single source for rail avoidance.
    var c001TrailingSafeInset: CGFloat {
        get { self[C001TrailingSafeInsetKey.self] }
        set { self[C001TrailingSafeInsetKey.self] = newValue }
    }
}

private struct C001ContainerTopInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

public extension EnvironmentValues {
    /// Measured global y of the capsule-overlay container origin
    /// at the tab roots (build55 iPad top rule): frame top +
    /// safe-area top of a tab root view, i.e. directly under the
    /// system top bar (iPad tab bar row with toolbar buttons).
    /// 0 until first measured; central formula falls back to a
    /// constant estimate for that first frame.
    var c001ContainerTopInset: CGFloat {
        get { self[C001ContainerTopInsetKey.self] }
        set { self[C001ContainerTopInsetKey.self] = newValue }
    }
}

private struct C001TopSafeInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

public extension EnvironmentValues {
    /// Real top safe-area inset measured at the root (outer/landscape 0,
    /// inner portrait 82, ordinary iPhone 59). Top frost height derives
    /// from it per form instead of one fixed 170 (build28).
    var c001TopSafeInset: CGFloat {
        get { self[C001TopSafeInsetKey.self] }
        set { self[C001TopSafeInsetKey.self] = newValue }
    }
}

private struct C001ReadableWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

public extension EnvironmentValues {
    /// Measured system readable width (build56): observed via
    /// environment so column-width consumers re-render when it
    /// lands -- the static alone did not invalidate views, so
    /// only self-measuring decks (banner) followed the width.
    var c001ReadableWidth: CGFloat {
        get { self[C001ReadableWidthKey.self] }
        set { self[C001ReadableWidthKey.self] = newValue }
    }
}

private struct C001UsableWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

public extension EnvironmentValues {
    /// Current safe-area usable width measured at the root. Single truth for
    /// width derivation; cached per-view measurements must clamp to this.
    var c001UsableWidth: CGFloat {
        get { self[C001UsableWidthKey.self] }
        set { self[C001UsableWidthKey.self] = newValue }
    }
}

public struct C001BannerProbeWidths: Equatable, Sendable {
    public var available: CGFloat = 0
    public var effective: CGFloat = 0
    public init(available: CGFloat = 0, effective: CGFloat = 0) {
        self.available = available
        self.effective = effective
    }
}

public struct C001BannerWidthPreferenceKey: PreferenceKey {
    public static let defaultValue = C001BannerProbeWidths()
    public static func reduce(value: inout C001BannerProbeWidths, nextValue: () -> C001BannerProbeWidths) {
        let next = nextValue()
        if next.available > 0 { value = next }
    }
}

/// Partition wall probe: usable width, fitted wall width, wall height
/// (incl. top/bottom padding) vs available height. One page iff wall <= avail.
public struct C001PartitionProbe: Equatable, Sendable {
    public var gridWidth: CGFloat = 0
    public var effectiveWidth: CGFloat = 0
    public var wallHeight: CGFloat = 0
    public var availableHeight: CGFloat = 0
    public init(gridWidth: CGFloat = 0, effectiveWidth: CGFloat = 0, wallHeight: CGFloat = 0, availableHeight: CGFloat = 0) {
        self.gridWidth = gridWidth
        self.effectiveWidth = effectiveWidth
        self.wallHeight = wallHeight
        self.availableHeight = availableHeight
    }
}

public struct C001PartitionProbePreferenceKey: PreferenceKey {
    public static let defaultValue = C001PartitionProbe()
    public static func reduce(value: inout C001PartitionProbe, nextValue: () -> C001PartitionProbe) {
        let next = nextValue()
        if next.gridWidth > 0 { value = next }
    }
}

/// Feed image-deck width reported up for the debug probe.
public struct C001DeckWidthPreferenceKey: PreferenceKey {
    public static let defaultValue = C001BannerProbeWidths()
    public static func reduce(value: inout C001BannerProbeWidths, nextValue: () -> C001BannerProbeWidths) {
        let next = nextValue()
        if next.available > 0 { value = next }
    }
}

/// Reply multi-image deck width probe (build51-probe): a comment card
/// with a photo stack rendered wider than the content column. Reports
/// the deck's measured container, cap, cached available and effective
/// widths plus image count; the reply row reports its card width and
/// media count. Widths only (no y), so scrolling never churns state.
public struct C001ReplyDeckProbe: Equatable, Sendable {
    public var imageCount: Int = 0
    public var containerWidth: CGFloat = 0
    public var widthCap: CGFloat = 0
    public var available: CGFloat = 0
    public var effective: CGFloat = 0
    public var cardWidth: CGFloat = 0
    public var cardMediaCount: Int = 0
    public init() {}
}

public struct C001ReplyDeckProbePreferenceKey: PreferenceKey {
    public static let defaultValue = C001ReplyDeckProbe()
    public static func reduce(value: inout C001ReplyDeckProbe, nextValue: () -> C001ReplyDeckProbe) {
        let next = nextValue()
        // Prefer the widest card / a multi-image deck: the suspect is
        // the one exceeding the column, not whichever rendered last.
        if next.cardWidth > value.cardWidth {
            value.cardWidth = next.cardWidth
            value.cardMediaCount = next.cardMediaCount
        }
        if next.imageCount > 1, next.containerWidth >= value.containerWidth {
            value.imageCount = next.imageCount
            value.containerWidth = next.containerWidth
            value.widthCap = next.widthCap
            value.available = next.available
            value.effective = next.effective
        }
    }
}

public struct C001PagerProbe: Equatable, Sendable {
    public var offsetX: CGFloat = 0
    public var pageWidth: CGFloat = 0
    public var index: Int = 0
    public init(offsetX: CGFloat = 0, pageWidth: CGFloat = 0, index: Int = 0) {
        self.offsetX = offsetX; self.pageWidth = pageWidth; self.index = index
    }
}

public struct C001PagerPreferenceKey: PreferenceKey {
    public static let defaultValue = C001PagerProbe()
    public static func reduce(value: inout C001PagerProbe, nextValue: () -> C001PagerProbe) {
        let next = nextValue()
        if next.pageWidth > 0 { value = next }
    }
}

/// Capsule alignment probe (build20-probe): global frames of the home
/// floating glass base, the first category capsule inside it, and the
/// post-card column below. Exported from the probe overlay so edge
/// alignment can be verified from data, not screenshots. Formal builds
/// set probeEnabled=false in RootTabView; this code is retained.
public struct C001CapsuleProbe: Equatable, Sendable {
    public var glass: CGRect = .zero
    public var firstCapsule: CGRect = .zero
    public var card: CGRect = .zero
    public init(glass: CGRect = .zero, firstCapsule: CGRect = .zero, card: CGRect = .zero) {
        self.glass = glass; self.firstCapsule = firstCapsule; self.card = card
    }
}

/// Non-observed probe storage (build21): capsule frames are written here
/// from geometry callbacks and read only when exporting / when the root
/// overlay happens to re-render. Writing probe values into root @State
/// invalidated the whole TabView on every scroll frame (the card column's
/// global y changes continuously while scrolling) and made scrolling lag
/// in all three forms.
@MainActor
public final class C001ProbeStore {
    public static let shared = C001ProbeStore()
    public var capsule = C001CapsuleProbe()
    public var searchField: CGRect = .zero
    private init() {}
}

public struct C001CapsuleProbePreferenceKey: PreferenceKey {
    public static let defaultValue = C001CapsuleProbe()
    public static func reduce(value: inout C001CapsuleProbe, nextValue: () -> C001CapsuleProbe) {
        let next = nextValue()
        if next.glass.width > 0 { value.glass = next.glass }
        if next.firstCapsule.width > 0 { value.firstCapsule = next.firstCapsule }
        if next.card.width > 0 { value.card = next.card }
    }
}

/// Feed pager width reported up for the debug probe.
public struct C001FeedWidthPreferenceKey: PreferenceKey {
    public static let defaultValue: CGSize = .zero
    public static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 { value = next }
    }
}

public enum RootTab: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case home = "home"
    case partition = "partition"
    case publish = "publish"
    case follow = "follow"
    case swipe = "swipe"
    case profile = "profile"
    case search = "search"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "首页"
        case .partition: return "分区"
        case .follow: return "关注"
        case .publish: return "发布"
        case .swipe: return "发现"
        case .profile: return "我的"
        case .search: return "搜索"
        }
    }

    public var systemImage: String {
        switch self {
        case .home: return "house"
        case .partition: return "square.grid.2x2"
        case .follow: return "person.2"
        case .publish: return "plus.circle.fill"
        case .swipe: return "safari"
        case .profile: return "person.crop.circle"
        case .search: return "magnifyingglass"
        }
    }
}

public struct RootTabConfiguration: Codable, Equatable, Sendable {
    public static let defaultOrder: [RootTab] = [
        .home,
        .partition,
        .publish,
        .swipe,
        .profile,
        .search,
        .follow
    ]
    public static let defaultHidden: Set<RootTab> = [.search, .follow]
    public static let requiredTabs: Set<RootTab> = [.home, .profile] // only 首页/我的必选 (build35)
    public static let maxVisibleCount: Int = 5

    public var order: [RootTab]
    public var hidden: Set<RootTab>

    public init(
        order: [RootTab] = RootTabConfiguration.defaultOrder,
        hidden: Set<RootTab> = RootTabConfiguration.defaultHidden
    ) {
        var resolved: [RootTab] = []
        for tab in order where Self.defaultOrder.contains(tab) && !resolved.contains(tab) {
            resolved.append(tab)
        }
        for tab in Self.defaultOrder where !resolved.contains(tab) {
            resolved.append(tab)
        }
        self.order = resolved

        // Only 首页/我的 can never be hidden (build35).
        var cleanHidden = hidden.subtracting(Self.requiredTabs)
        // Enforce maximum 5 visible tabs so iOS never collapses the bottom bar into a broken "More" tab.
        var visibleCount = 0
        for tab in resolved {
            if Self.requiredTabs.contains(tab) {
                visibleCount += 1
            }
        }
        for tab in resolved where !Self.requiredTabs.contains(tab) {
            if !cleanHidden.contains(tab) {
                if visibleCount < Self.maxVisibleCount {
                    visibleCount += 1
                } else {
                    cleanHidden.insert(tab)
                }
            }
        }
        self.hidden = cleanHidden
    }

    public var visibleTabs: [RootTab] {
        // User-configured order minus hidden (build35: was hard-coded
        // five, so editor choices never took effect). 发布 is an
        // action tab intercepted by RootTabView when present.
        order.filter { !hidden.contains($0) }
    }
}

public struct ScopedSearchContext: Hashable, Codable, Sendable {
    public enum Kind: String, Hashable, Codable, Sendable {
        case topic
        case product
        case app
        case dyh
        case board
        case user

        public var scopeLabel: String {
            switch self {
            case .topic: return "话题"
            case .product: return "数码"
            case .app: return "应用"
            case .dyh: return "看看号"
            case .board: return "板块"
            case .user: return "用户"
            }
        }
    }

    public let kind: Kind
    public let title: String
    public let pageType: String
    public let pageParam: String
    public let boardLink: String

    public init(
        kind: Kind,
        title: String,
        pageType: String,
        pageParam: String,
        boardLink: String = ""
    ) {
        self.kind = kind
        self.title = title
        self.pageType = pageType
        self.pageParam = pageParam
        self.boardLink = boardLink
    }

    public static func board(link: String, title: String) -> ScopedSearchContext {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLink = link.hasPrefix("#/") ? String(link.dropFirst(1)) : link
        let comp = URLComponents(string: normalizedLink)
            ?? normalizedLink.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URLComponents.init(string:))
        let queryItems = comp?.queryItems ?? []

        func queryValue(_ names: [String]) -> String? {
            for name in names {
                if let val = queryItems.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.value?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !val.isEmpty {
                    return val
                }
            }
            return nil
        }

        if let tagParam = queryValue(["tag"]) {
            return ScopedSearchContext(
                kind: .board,
                title: cleanTitle.isEmpty ? TopicItem.cleanTitle(tagParam) : cleanTitle,
                pageType: "tag",
                pageParam: TopicItem.cleanTitle(tagParam),
                boardLink: link
            )
        }
        if normalizedLink.lowercased().contains("/product/"),
           let pid = queryValue(["id", "productId", "product_id"]) {
            return ScopedSearchContext(
                kind: .board,
                title: cleanTitle.isEmpty ? "数码板块" : cleanTitle,
                pageType: "product_phone",
                pageParam: pid,
                boardLink: link
            )
        }
        let fallbackParam = cleanTitle.isEmpty ? (FeedLink.inferredPageTitle(from: link) ?? "") : cleanTitle
        return ScopedSearchContext(
            kind: .board,
            title: cleanTitle.isEmpty ? fallbackParam : cleanTitle,
            pageType: "tag",
            pageParam: fallbackParam,
            boardLink: link
        )
    }
}

public enum AppRoute: Hashable, Sendable {
    case feed(id: String, initial: FeedItem? = nil, transitionID: String? = nil, scrollToComments: Bool = false)
    case user(uid: String, initialUsername: String? = nil, initialAvatar: String? = nil, transitionID: String? = nil, initialTab: String? = nil)
    case topic(tag: String, transitionID: String? = nil)
    case product(id: String, initialTitle: String? = nil, transitionID: String? = nil)
    case app(id: String, initialTitle: String? = nil, transitionID: String? = nil)
    case collection(id: String, initialTitle: String? = nil, transitionID: String? = nil)
    case album(id: String, initialTitle: String? = nil, transitionID: String? = nil)
    case dyh(id: String, initialTitle: String? = nil, transitionID: String? = nil)
    case event(id: String, initial: EventItem? = nil, transitionID: String? = nil)
    case page(link: String, title: String, transitionID: String? = nil)
    case scopedSearch(context: ScopedSearchContext, transitionID: String? = nil)
    case partitionHub(transitionID: String? = nil)
    case followFeed(transitionID: String? = nil)
    case productCategoryBrowser(initialCategory: String? = nil, transitionID: String? = nil)
    case coolpic(tag: String, transitionID: String? = nil)
    case search
    case messages
    case chat(ukey: String, uid: String, username: String, avatar: String, transitionID: String? = nil)
    case history(transitionID: String? = nil)
    case favorites(transitionID: String? = nil)
    case localFollowList(transitionID: String? = nil)
    case myRecentVisits(transitionID: String? = nil)
    case myLikes(transitionID: String? = nil)
    case myReplies(transitionID: String? = nil)
    case accounts(transitionID: String? = nil)
    case settings(transitionID: String? = nil)
    case contentFilterSettings(transitionID: String? = nil)
    case blacklist(isTopic: Bool, transitionID: String? = nil)
    case deviceIdentity(transitionID: String? = nil)
    case protocolParams(transitionID: String? = nil)
    case about(transitionID: String? = nil)
    case web(url: URL, transitionID: String? = nil)

    public var transitionID: String? {
        switch self {
        case let .feed(_, _, id, _),
             let .user(_, _, _, id, _),
             let .topic(_, id),
             let .product(_, _, id),
             let .app(_, _, id),
             let .collection(_, _, id),
             let .album(_, _, id),
             let .dyh(_, _, id),
             let .event(_, _, id),
             let .page(_, _, id),
             let .scopedSearch(_, id),
             let .partitionHub(id),
             let .followFeed(id),
             let .productCategoryBrowser(_, id),
             let .coolpic(_, id),
             let .chat(_, _, _, _, id),
             let .history(id),
             let .favorites(id),
             let .localFollowList(id),
             let .myRecentVisits(id),
             let .myLikes(id),
             let .myReplies(id),
             let .accounts(id),
             let .settings(id),
             let .contentFilterSettings(id),
             let .blacklist(_, id),
             let .deviceIdentity(id),
             let .protocolParams(id),
             let .about(id),
             let .web(_, id):
            return id
        case .search, .messages:
            return nil
        }
    }

    public func withTransitionID(_ id: String?) -> AppRoute {
        switch self {
        case let .feed(fid, initial, _, scrollToComments):
            return .feed(id: fid, initial: initial, transitionID: id, scrollToComments: scrollToComments)
        case let .user(uid, name, avatar, _, tab): return .user(uid: uid, initialUsername: name, initialAvatar: avatar, transitionID: id, initialTab: tab)
        case let .topic(tag, _): return .topic(tag: tag, transitionID: id)
        case let .product(pid, title, _): return .product(id: pid, initialTitle: title, transitionID: id)
        case let .app(aid, title, _): return .app(id: aid, initialTitle: title, transitionID: id)
        case let .collection(cid, title, _): return .collection(id: cid, initialTitle: title, transitionID: id)
        case let .album(aid, title, _): return .album(id: aid, initialTitle: title, transitionID: id)
        case let .dyh(did, title, _): return .dyh(id: did, initialTitle: title, transitionID: id)
        case let .event(eid, initial, _): return .event(id: eid, initial: initial, transitionID: id)
        case let .page(link, title, _): return .page(link: link, title: title, transitionID: id)
        case let .scopedSearch(context, _): return .scopedSearch(context: context, transitionID: id)
        case .partitionHub: return .partitionHub(transitionID: id)
        case .followFeed: return .followFeed(transitionID: id)
        case let .productCategoryBrowser(initialCategory, _): return .productCategoryBrowser(initialCategory: initialCategory, transitionID: id)
        case let .coolpic(tag, _): return .coolpic(tag: tag, transitionID: id)
        case .search: return .search
        case .messages: return .messages
        case let .chat(ukey, uid, username, avatar, _): return .chat(ukey: ukey, uid: uid, username: username, avatar: avatar, transitionID: id)
        case .history: return .history(transitionID: id)
        case .favorites: return .favorites(transitionID: id)
        case .localFollowList: return .localFollowList(transitionID: id)
        case .myRecentVisits: return .myRecentVisits(transitionID: id)
        case .myLikes: return .myLikes(transitionID: id)
        case .myReplies: return .myReplies(transitionID: id)
        case .accounts: return .accounts(transitionID: id)
        case .settings: return .settings(transitionID: id)
        case .contentFilterSettings: return .contentFilterSettings(transitionID: id)
        case let .blacklist(isTopic, _): return .blacklist(isTopic: isTopic, transitionID: id)
        case .deviceIdentity: return .deviceIdentity(transitionID: id)
        case .protocolParams: return .protocolParams(transitionID: id)
        case .about: return .about(transitionID: id)
        case let .web(url, _): return .web(url: url, transitionID: id)
        }
    }

    public static func from(feedLink: FeedLink, preferredTitle: String? = nil, transitionID: String? = nil) -> AppRoute {
        let cleanTitle = preferredTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleArg = (cleanTitle?.isEmpty == false) ? cleanTitle : nil
        switch feedLink {
        case let .topic(tag): return .topic(tag: tag, transitionID: transitionID)
        case let .user(uid): return .user(uid: uid, transitionID: transitionID)
        case let .feed(id): return .feed(id: id, transitionID: transitionID)
        case let .product(id): return .product(id: id, initialTitle: titleArg, transitionID: transitionID)
        case let .app(id): return .app(id: id, initialTitle: titleArg, transitionID: transitionID)
        case let .collection(id): return .collection(id: id, initialTitle: titleArg, transitionID: transitionID)
        case let .album(id): return .album(id: id, initialTitle: titleArg, transitionID: transitionID)
        case let .dyh(id): return .dyh(id: id, initialTitle: titleArg, transitionID: transitionID)
        case let .event(id): return .event(id: id, transitionID: transitionID)
        case let .question(id): return .feed(id: id, transitionID: transitionID)
        case let .vote(id): return .feed(id: id, transitionID: transitionID)
        case let .page(link):
            if link.lowercased().contains("/product/categorylist") {
                let queryTitle: String? = {
                    guard let comp = URLComponents(string: link),
                          let items = comp.queryItems else { return nil }
                    for key in ["title", "category", "name", "tab", "id", "categoryId"] {
                        if let val = items.first(where: { $0.name.caseInsensitiveCompare(key) == .orderedSame })?.value?
                            .trimmingCharacters(in: .whitespacesAndNewlines),
                           !val.isEmpty {
                            return val
                        }
                    }
                    return nil
                }()
                let initialCat = titleArg ?? queryTitle
                return .productCategoryBrowser(initialCategory: initialCat, transitionID: transitionID)
            }
            let resolvedTitle = titleArg
                ?? FeedLink.inferredPageTitle(from: link)
                ?? "列表"
            return .page(link: link, title: resolvedTitle, transitionID: transitionID)
        case let .web(url): return .web(url: url, transitionID: transitionID)
        }
    }
}

public struct VideoPlayerPresentation: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public let url: URL
    public let title: String
    public let sourceID: String?

    public init(url: URL, title: String = "", sourceID: String? = nil) {
        self.url = url
        self.title = title
        self.sourceID = sourceID
    }
}

public struct ChatMediaContext: Hashable, Sendable {
    public let messageID: String?
    public let rawRequestURL: String
    public let localImageData: Data?

    public init(messageID: String? = nil, rawRequestURL: String, localImageData: Data? = nil) {
        self.messageID = messageID
        self.rawRequestURL = rawRequestURL
        self.localImageData = localImageData
    }
}

public struct MediaViewerPresentation: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public let items: [FeedMedia]
    public let initialIndex: Int
    public let sourcePrefix: String?
    public let chatContextsByIndex: [Int: ChatMediaContext]

    public init(
        items: [FeedMedia],
        initialIndex: Int = 0,
        sourcePrefix: String? = nil,
        chatContextsByIndex: [Int: ChatMediaContext] = [:]
    ) {
        self.items = items
        self.initialIndex = max(0, min(initialIndex, max(0, items.count - 1)))
        self.sourcePrefix = sourcePrefix
        self.chatContextsByIndex = chatContextsByIndex
    }

    public func sourceID(at index: Int) -> String? {
        sourcePrefix.map { "\($0)-\(index)" }
    }
}

public enum ComposeTargetKind: String, Hashable, Sendable {
    case tag
    case product = "product_phone"
    case apk
    case question
    case dyh
}

public struct ComposeTargetContext: Hashable, Sendable {
    public var kind: ComposeTargetKind?
    public var id: String
    public var title: String
    public var logo: String
    public var subTabs: [ProductSubTabMetadata]
    public var defaultSubTabID: String
    public var defaultSubTabTitle: String
    public var allowRating: Bool
    public var preferredPublishKind: FeedPublishKind
    public var defaultTags: [String]
    public var defaultDyhID: String
    public var defaultDyhTitle: String
    public var ershouTypeID: String
    public var ershouProductID: String
    public var questionID: String
    public var questionTitle: String

    public init(
        kind: ComposeTargetKind? = nil,
        id: String = "",
        title: String = "",
        logo: String = "",
        subTabs: [ProductSubTabMetadata] = [],
        defaultSubTabID: String = "",
        defaultSubTabTitle: String = "",
        allowRating: Bool = false,
        preferredPublishKind: FeedPublishKind = .feed,
        defaultTags: [String] = [],
        defaultDyhID: String = "",
        defaultDyhTitle: String = "",
        ershouTypeID: String = "",
        ershouProductID: String = "",
        questionID: String = "",
        questionTitle: String = ""
    ) {
        self.kind = kind
        self.id = id
        self.title = title
        self.logo = logo
        self.subTabs = subTabs
        self.defaultSubTabID = defaultSubTabID
        self.defaultSubTabTitle = defaultSubTabTitle
        self.allowRating = allowRating
        self.preferredPublishKind = preferredPublishKind
        self.defaultTags = defaultTags
        self.defaultDyhID = defaultDyhID
        self.defaultDyhTitle = defaultDyhTitle
        self.ershouTypeID = ershouTypeID
        self.ershouProductID = ershouProductID
        self.questionID = questionID
        self.questionTitle = questionTitle
    }
}

public enum ComposeContextResolver: Sendable {
    public static func forTopic(
        tag: String,
        topic: TopicItem?,
        activeTab: HomeSection?,
        allTabs: [HomeSection]
    ) -> ComposeTargetContext {
        let baseTag = TopicItem.cleanTitle((topic?.title.isEmpty == false ? topic!.title : tag))
        var resolvedTag = baseTag
        var extraTags: [String] = []
        var preferredKind: FeedPublishKind = .feed

        if let tab = activeTab {
            let params = queryParams(from: tab.url)
            if let fabNode = params["fabTargetNode"],
               let subTopic = parseTopicNodeName(from: fabNode),
               subTopic != baseTag {
                resolvedTag = subTopic
            } else if let explicitTag = params["tag"].map(TopicItem.cleanTitle),
                      !explicitTag.isEmpty,
                      explicitTag != baseTag,
                      isSubTopicURL(tab.url) {
                resolvedTag = explicitTag
            } else if let filterTag = params["filterTag"].map(TopicItem.cleanTitle),
                      !filterTag.isEmpty,
                      filterTag != baseTag {
                extraTags.append(filterTag)
            }

            if isRatingTab(title: tab.title, url: tab.url) {
                preferredKind = .rating
            } else if isArticleTab(title: tab.title, url: tab.url) {
                preferredKind = .article
            } else if isErshouTab(title: tab.title, url: tab.url) {
                preferredKind = .ershou
            }
        }

        let canRate = (topic?.allowRate == true)
            || (topic?.openRate == true)
            || allTabs.contains(where: { isRatingTab(title: $0.title, url: $0.url) })
            || preferredKind == .rating

        let resolvedTopicID: String = {
            if resolvedTag == baseTag,
               let tid = topic?.id.trimmingCharacters(in: .whitespacesAndNewlines),
               !tid.isEmpty,
               !tid.hasPrefix("topic-"),
               tid.allSatisfy(\.isNumber) {
                return tid
            }
            return resolvedTag
        }()

        return ComposeTargetContext(
            kind: resolvedTag.isEmpty ? nil : .tag,
            id: resolvedTopicID,
            title: resolvedTag,
            logo: topic?.logo ?? "",
            allowRating: canRate,
            preferredPublishKind: preferredKind,
            defaultTags: extraTags,
            ershouProductID: topic?.bindProductID ?? ""
        )
    }

    public static func forProduct(
        productID: String,
        initialTitle: String?,
        product: ProductItem?,
        selectedChipTitle: String,
        selectedChipID: String
    ) -> ComposeTargetContext {
        let resolvedID = (product?.id.isEmpty == false && product?.id != "0") ? product!.id : productID
        let resolvedTitle = (product?.title.isEmpty == false ? product!.title : (initialTitle ?? ""))
        let params = queryParams(from: selectedChipID)

        if let fabNode = params["fabTargetNode"],
           let subTopic = parseTopicNodeName(from: fabNode) {
            return ComposeTargetContext(
                kind: .tag,
                id: subTopic,
                title: subTopic,
                logo: product?.logo ?? "",
                allowRating: product?.allowRate ?? false,
                preferredPublishKind: .feed,
                ershouProductID: resolvedID
            )
        }

        if let explicitTag = params["tag"].map(TopicItem.cleanTitle),
           !explicitTag.isEmpty,
           isSubTopicURL(selectedChipID),
           !selectedChipID.lowercased().contains("product/feedlist"),
           !selectedChipID.lowercased().contains("productfeedlist") {
            return ComposeTargetContext(
                kind: .tag,
                id: explicitTag,
                title: explicitTag,
                logo: product?.logo ?? "",
                allowRating: product?.allowRate ?? false,
                preferredPublishKind: .feed,
                ershouProductID: resolvedID
            )
        }

        var matchedSubTabID = ""
        var matchedSubTabTitle = ""
        let subTabs = product?.subTabs ?? []
        let urlSubID = params["sub_id"] ?? params["tsubid"] ?? ""
        if ["1", "2", "3", "4", "5", "6"].contains(urlSubID) {
            matchedSubTabID = urlSubID
            matchedSubTabTitle = subTabs.first(where: { $0.pageName == urlSubID })?.title ?? selectedChipTitle
        } else if let byTitle = subTabs.first(where: { $0.title == selectedChipTitle && ["1", "2", "3", "4", "5", "6"].contains($0.pageName) }) {
            matchedSubTabID = byTitle.pageName
            matchedSubTabTitle = byTitle.title
        }

        var preferredKind: FeedPublishKind = .feed
        if isRatingTab(title: selectedChipTitle, url: selectedChipID) {
            preferredKind = .rating
        } else if isArticleTab(title: selectedChipTitle, url: selectedChipID) {
            preferredKind = .article
        } else if isErshouTab(title: selectedChipTitle, url: selectedChipID) {
            preferredKind = .ershou
        }

        return ComposeTargetContext(
            kind: resolvedID.isEmpty ? nil : .product,
            id: resolvedID,
            title: resolvedTitle,
            logo: product?.logo ?? "",
            subTabs: subTabs,
            defaultSubTabID: matchedSubTabID,
            defaultSubTabTitle: matchedSubTabTitle,
            allowRating: product?.allowRate ?? true,
            preferredPublishKind: preferredKind,
            ershouProductID: resolvedID
        )
    }

    public static func forApp(appID: String, initialTitle: String?, app: AppItem?) -> ComposeTargetContext {
        let resolvedID = (app?.id.isEmpty == false && app?.id != "0") ? app!.id : appID
        let resolvedTitle = (app?.title.isEmpty == false ? app!.title : (initialTitle ?? "应用"))
        return ComposeTargetContext(
            kind: resolvedID.isEmpty ? nil : .apk,
            id: resolvedID,
            title: resolvedTitle,
            logo: app?.logo ?? "",
            allowRating: app?.allowRating ?? false,
            preferredPublishKind: .comment
        )
    }

    public static func forDyh(dyhID: String, initialTitle: String?, dyh: DyhItem?) -> ComposeTargetContext {
        let resolvedID = (dyh?.id.isEmpty == false && dyh?.id != "0") ? dyh!.id : dyhID
        let resolvedTitle = (dyh?.title.isEmpty == false ? dyh!.title : (initialTitle ?? ""))
        return ComposeTargetContext(
            preferredPublishKind: .feed,
            defaultDyhID: resolvedID,
            defaultDyhTitle: resolvedTitle
        )
    }

    public static func forCoolPic(tag: String) -> ComposeTargetContext {
        let clean = TopicItem.cleanTitle(tag)
        let targetTag = (clean.isEmpty || clean == "全部") ? "酷图" : clean
        return ComposeTargetContext(
            kind: .tag,
            id: targetTag,
            title: targetTag,
            preferredPublishKind: .feed
        )
    }

    public static func forQuestion(id: String, title: String) -> ComposeTargetContext {
        ComposeTargetContext(
            preferredPublishKind: .answer,
            questionID: id,
            questionTitle: title
        )
    }

    public static func forHomeTab(tab: HomeTabType, selectedSubCategory: HomeSection?) -> ComposeTargetContext? {
        if let selectedSubCategory,
           let pageCtx = forPage(
               link: selectedSubCategory.url,
               pageTitle: selectedSubCategory.title,
               activeTab: selectedSubCategory,
               metadata: nil
           ) {
            return pageCtx
        }
        switch tab {
        case .coolpic:
            return forCoolPic(tag: selectedSubCategory?.title ?? "酷图")
        case .secondHand:
            return ComposeTargetContext(preferredPublishKind: .ershou)
        default:
            return nil
        }
    }

    public static func forPage(
        link: String,
        pageTitle: String,
        activeTab: HomeSection?,
        metadata: PagePublishMetadata?
    ) -> ComposeTargetContext? {
        let activeURL = (activeTab?.url.isEmpty == false ? activeTab!.url : link)
        let params = queryParams(from: activeURL)
        let preferredErshou = (metadata?.isErshouPage == true)
            || isErshouTab(title: activeTab?.title ?? pageTitle, url: activeURL)
        let dyhID = [metadata?.dyhID ?? "", params["dyhId"] ?? ""].first { !$0.isEmpty } ?? ""

        let nodeCandidates = [metadata?.fabTargetNode ?? "", params["fabTargetNode"] ?? ""].filter { !$0.isEmpty }
        for node in nodeCandidates {
            if let topicName = parseTopicNodeName(from: node) {
                return ComposeTargetContext(
                    kind: .tag,
                    id: topicName,
                    title: topicName,
                    preferredPublishKind: preferredErshou ? .ershou : .feed,
                    defaultDyhID: dyhID
                )
            }
            if let productID = parsePrefixedID(from: node, prefixes: ["product_phone-", "product-"]) {
                return ComposeTargetContext(
                    kind: .product,
                    id: productID,
                    title: pageTitle.isEmpty ? "数码产品" : pageTitle,
                    allowRating: true,
                    preferredPublishKind: preferredErshou ? .ershou : .feed,
                    defaultDyhID: dyhID,
                    ershouProductID: productID
                )
            }
            if let apkID = parsePrefixedID(from: node, prefixes: ["apk-"]) {
                return ComposeTargetContext(
                    kind: .apk,
                    id: apkID,
                    title: pageTitle.isEmpty ? "应用" : pageTitle,
                    preferredPublishKind: .comment,
                    defaultDyhID: dyhID
                )
            }
        }

        if let fabURL = metadata?.fabURL, !fabURL.isEmpty,
           let linkTarget = FeedLink.resolve(fabURL) {
            if case let .topic(tag) = linkTarget {
                let clean = TopicItem.cleanTitle(tag)
                if !clean.isEmpty {
                    return ComposeTargetContext(kind: .tag, id: clean, title: clean, preferredPublishKind: preferredErshou ? .ershou : .feed, defaultDyhID: dyhID)
                }
            } else if case let .product(pid) = linkTarget {
                return ComposeTargetContext(kind: .product, id: pid, title: pageTitle, allowRating: true, preferredPublishKind: preferredErshou ? .ershou : .feed, defaultDyhID: dyhID, ershouProductID: pid)
            }
        }

        let resolvedTarget = FeedLink.resolve(activeURL)
        switch resolvedTarget {
        case let .topic(tag):
            let clean = TopicItem.cleanTitle(tag)
            if !clean.isEmpty {
                return ComposeTargetContext(kind: .tag, id: clean, title: clean, preferredPublishKind: preferredErshou ? .ershou : .feed, defaultDyhID: dyhID)
            }
        case let .product(pid):
            return ComposeTargetContext(kind: .product, id: pid, title: pageTitle, allowRating: true, preferredPublishKind: preferredErshou ? .ershou : .feed, defaultDyhID: dyhID, ershouProductID: pid)
        case let .app(aid):
            return ComposeTargetContext(kind: .apk, id: aid, title: pageTitle, preferredPublishKind: .comment, defaultDyhID: dyhID)
        case let .dyh(did):
            return ComposeTargetContext(preferredPublishKind: .feed, defaultDyhID: did, defaultDyhTitle: pageTitle)
        default:
            break
        }

        let tagCandidate = [
            params["filterTag"],
            params["tag"],
            metadata?.filterTag,
            extractBoardTag(from: activeURL)
        ].compactMap { $0 }.map(TopicItem.cleanTitle).first { !$0.isEmpty && $0 != "全部" }

        if let tagCandidate {
            return ComposeTargetContext(
                kind: .tag,
                id: tagCandidate,
                title: tagCandidate,
                preferredPublishKind: preferredErshou ? .ershou : .feed,
                defaultDyhID: dyhID
            )
        }

        if let orKeywords = ([params["orTagKeywords"], metadata?.orTagKeywords].compactMap { $0 }.first { !$0.isEmpty }) {
            let firstTag = orKeywords
                .split(whereSeparator: { $0 == "," || $0 == "|" || $0 == " " })
                .map { TopicItem.cleanTitle(String($0)) }
                .first { !$0.isEmpty }
            if let firstTag {
                return ComposeTargetContext(
                    kind: .tag,
                    id: firstTag,
                    title: firstTag,
                    preferredPublishKind: preferredErshou ? .ershou : .feed,
                    defaultDyhID: dyhID
                )
            }
        }

        if preferredErshou || !dyhID.isEmpty {
            return ComposeTargetContext(
                preferredPublishKind: preferredErshou ? .ershou : .feed,
                defaultDyhID: dyhID
            )
        }

        return nil
    }

    private static func parseTopicNodeName(from rawNode: String) -> String? {
        let trimmed = rawNode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("topic-") else { return nil }
        let suffix = TopicItem.cleanTitle(String(trimmed.dropFirst("topic-".count)))
        return suffix.isEmpty ? nil : suffix
    }

    private static func parsePrefixedID(from raw: String, prefixes: [String]) -> String? {
        let lower = raw.lowercased()
        for prefix in prefixes where lower.hasPrefix(prefix) {
            let rest = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { return rest }
        }
        return nil
    }

    private static func extractBoardTag(from link: String) -> String? {
        guard let range = link.range(of: "/board/") else { return nil }
        let tail = String(link[range.upperBound...])
            .split(whereSeparator: { $0 == "?" || $0 == "&" || $0 == "/" })
            .first
            .map(String.init) ?? ""
        let decoded = (tail.removingPercentEncoding ?? tail).trimmingCharacters(in: .whitespacesAndNewlines)
        return decoded.isEmpty ? nil : decoded
    }

    private static func queryParams(from rawURL: String) -> [String: String] {
        var result: [String: String] = [:]
        var stack: [String] = [rawURL]
        var visited = Set<String>()
        while let current = stack.popLast(), visited.insert(current).inserted {
            let normalized = current.hasPrefix("#") ? String(current.dropFirst()) : current
            let prefixed = (normalized.contains("?") && !normalized.hasPrefix("/") && !normalized.hasPrefix("http"))
                ? "/" + normalized
                : normalized
            let comps = URLComponents(string: prefixed)
                ?? prefixed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URLComponents.init(string:))
            var pairs: [(String, String)] = []
            if let items = comps?.queryItems {
                pairs = items.map { ($0.name, $0.value ?? "") }
            } else if let qIndex = normalized.firstIndex(of: "?") {
                let queryPart = String(normalized[normalized.index(after: qIndex)...])
                pairs = queryPart.split(separator: "&").compactMap { entry in
                    let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
                    guard parts.count == 2 else { return nil }
                    return (parts[0].removingPercentEncoding ?? parts[0], parts[1])
                }
            }
            for (key, rawVal) in pairs {
                let val = rawVal.removingPercentEncoding ?? rawVal
                if !val.isEmpty, result[key] == nil {
                    result[key] = val
                }
                if key == "url", !val.isEmpty {
                    stack.append(val)
                }
                if key == "extraData",
                   let data = val.data(using: .utf8),
                   let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    for (k, v) in dict {
                        if let str = v as? String, !str.isEmpty, result[k] == nil {
                            result[k] = str
                        }
                    }
                }
            }
        }
        return result
    }

    private static func isSubTopicURL(_ url: String) -> Bool {
        let lower = url.lowercased()
        return lower.contains("multitagfeedlist")
            || lower.contains("tagfeedlist")
            || lower.contains("devicefeedlist")
            || lower.contains("fabtargetnode")
    }

    private static func isRatingTab(title: String, url: String) -> Bool {
        let lower = url.lowercased()
        return title.contains("评分")
            || title.contains("点评")
            || lower.contains("noderatinglist")
            || lower.contains("type=rating")
    }

    private static func isArticleTab(title: String, url: String) -> Bool {
        let lower = url.lowercased()
        return title.contains("图文") || lower.contains("feedarticle")
    }

    private static func isErshouTab(title: String, url: String) -> Bool {
        let lower = url.lowercased()
        return title.contains("二手") || title.contains("闲置") || lower.contains("ershou")
    }
}

public enum ComposeMode: Identifiable, Sendable {
    case newFeed
    case contextualFeed(ComposeTargetContext)
    case forward(FeedItem)
    case replyToFeed(feedID: String, authorName: String)
    case replyToComment(targetID: String, replyToName: String)

    public var targetContext: ComposeTargetContext? {
        if case let .contextualFeed(context) = self {
            return context
        }
        return nil
    }

    public var isNewFeed: Bool {
        switch self {
        case .newFeed, .contextualFeed: return true
        default: return false
        }
    }

    public var id: String {
        switch self {
        case .newFeed: return "newFeed"
        case let .contextualFeed(ctx):
            return "newFeed-\(ctx.kind?.rawValue ?? "none")-\(ctx.id)-\(ctx.defaultSubTabID)-\(ctx.preferredPublishKind.rawValue)-\(ctx.defaultTags.joined(separator: ","))"
        case let .forward(feed): return "forward-\(feed.id)"
        case let .replyToFeed(id, _): return "replyFeed-\(id)"
        case let .replyToComment(id, _): return "replyComment-\(id)"
        }
    }
}


/// Central frost height for no-capsule pages (build48 rule):
/// the top blank above where a capsule would sit (26 rail /
/// toolbar-button row bottom in top-bar forms).
private struct C001CentralTopFrostModifier: ViewModifier {
    var heightOverride: CGFloat? = nil // build77 toolbar-strip pages
    @Environment(\.c001TopSafeInset) private var topSafeInset
    @Environment(\.c001UsableWidth) private var usableWidth
    @Environment(\.c001ReadableWidth) private var readableWidthEnv // build56 invalidation
    @Environment(\.c001TrailingSafeInset) private var trailingSafeInset
    func body(content: Content) -> some View {
        let _ = readableWidthEnv
        content.c001TopGradientFrost(height: heightOverride ?? C001LayoutForm.topBlankFrostHeight(topSafeInset: topSafeInset, usableWidth: usableWidth, trailingInset: trailingSafeInset))
    }
}

public struct C001TopGradientFrost: View {
    public let height: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    public init(height: CGFloat) { self.height = height }
    public var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            // Dark: heavier black cover kills the material's whitish
            // cast (build28: visible micro-white layer at rest);
            // opening top nearly invisible, scrolled content still
            // frosts through. Light: lighter white cover.
            .overlay(colorScheme == .dark ? Color.black.opacity(0.62) : Color.white.opacity(0.18))
            .mask(
                LinearGradient(
                    colors: [.black, .black.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .ignoresSafeArea(.container, edges: [.top, .trailing])
            .allowsHitTesting(false)
    }
}

/// Top category capsule glass (build29): plain `.regular` glass reads
/// whitish over the dark/OLED page at night. Dark gets a black tint so
/// the capsule sits darker; light stays clear system glass. One口径
/// for the home capsule and every TopCategoryStrip.
private struct C001CapsuleGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    func body(content: Content) -> some View {
        content
            // build33: 2pt glass margin all around the selected
            // capsule. Items are 36 high in a 38 frame (1pt top/
            // bottom already), so pad horizontal 2 / vertical 1;
            // padding(1) left only 1pt on the sides (build32).
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
            .glassEffect(
                .regular.tint(colorScheme == .dark ? Color.black.opacity(0.18) : .clear),
                in: .capsule
            )
    }
}

public extension View {
    func c001CapsuleGlass() -> some View {
        modifier(C001CapsuleGlassModifier())
    }
}
