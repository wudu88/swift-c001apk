import CoolapkKit
import SwiftUI
import UIKit

/// Duo outer screen is portrait-only (466x678); media/video may rotate.
/// Inner screen and iPad keep all orientations. Single source of truth.
enum OrientationLock {
    nonisolated(unsafe) static var allowsLandscapeOnOuterScreen = false
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return .all }
        let size = window?.bounds.size ?? UIScreen.main.bounds.size
        let shortSide = min(size.width, size.height)
        let longSide = max(size.width, size.height)
        let isDuoOuterScreen = abs(shortSide - 466) < 2 && abs(longSide - 678) < 2
        guard isDuoOuterScreen else { return .allButUpsideDown }
        return OrientationLock.allowsLandscapeOnOuterScreen ? .allButUpsideDown : .portrait
    }
}

@main
struct C001APKApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState()
    @State private var backgroundEnteredAt: Date?

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
                .tint(appState.settings.accentColor)
                .preferredColorScheme(appState.settings.appearanceMode.colorScheme)
                .task {
                    URLCache.shared.memoryCapacity = 16 * 1024 * 1024
                    URLCache.shared.diskCapacity = 48 * 1024 * 1024
                    await appState.bootstrap()
                    appState.checkClipboardForCoolapkLink()
                    await ImagePipeline.shared.pruneDiskCacheIfNeeded()
                }
                .onOpenURL { url in
                    appState.handleIncomingOpenURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .background:
                        backgroundEnteredAt = Date()
                    case .active:
                        let returningFromBackground = (backgroundEnteredAt != nil)
                        backgroundEnteredAt = nil
                        appState.checkClipboardForCoolapkLink()
                        Task {
                            await CoolapkClient.shared.prepareForForeground(flushConnections: false)
                            if returningFromBackground {
                                await ImagePipeline.shared.pruneDiskCacheIfNeeded()
                            }
                        }
                    default:
                        break
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    appState.purgeTransientCaches()
                    RichTextRenderer.purgeCache()
                    EmojiBundleStore.purgeCache()
                    Task { await ImagePipeline.shared.purgeMemory() }
                }
        }
    }
}
