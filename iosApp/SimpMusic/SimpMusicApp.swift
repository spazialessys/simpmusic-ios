import SwiftUI
import Combine
import WebKit
import ComposeApp
// Sentry 9.35.0 is built in Swift 5 mode and declares `SentrySDK.metrics` as a plain `public static var`,
// which Swift 6 rejects as shared mutable state; its metrics API is documented as thread-safe.
@preconcurrency import Sentry

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        GoogleCastBridge.setUp()
        IosAppHooksKt.iosSetMetricsBridge(bridge: SentryMetricsBridge())
        IosAppHooksKt.iosSetWebViewLinkBridge(bridge: InAppWebViewLinkBridge())
        return true
    }

    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        // Kotlin keeps it and calls it once its background session has delivered every event, on the main
        // queue (IosDownloads.kt: BackgroundDownloadSession), where UIKit expects it.
        nonisolated(unsafe) let completion = completionHandler
        IosAppHooksKt.iosHandleBackgroundSessionEvents(identifier: identifier, completion: { completion() })
    }
}

/// Usage statistics through Sentry's metrics API, which is Swift-only. Telemetry.kt (common code) decides
/// what is sent and when; Sentry itself is started from Kotlin (MainViewController.kt) before any event goes out.
/// Nonisolated: Telemetry calls it from background threads (flush() blocks off the main thread).
nonisolated final class SentryMetricsBridge: NSObject, MetricsBridge {
    func count(name: String, attributes: [String: String]) {
        SentrySDK.metrics.count(name, value: 1, options: SentryMetricOptions(attributes: attributes))
    }

    func add(name: String, value: Double, attributes: [String: String]) {
        SentrySDK.metrics.distribution(name, value: value, options: SentryMetricOptions(attributes: attributes))
    }

    func flush() {
        SentrySDK.flush(timeout: 2)
    }

    /// Sampled on its own context: Sentry KMP cannot set the tracesSampler Android and Desktop use, and tracing
    /// stays off for everything else, as there.
    func appOpen() {
        let context = TransactionContext(name: "app.open", operation: "app.open", sampled: .yes,
                                         sampleRate: NSNumber(value: 1.0), sampleRand: nil)
        SentrySDK.startTransaction(transactionContext: context).finish()
    }
}

/// Wraps the navigation delegate of the in-app login WebViews (Cookies.ios.kt), see WebViewLinkBridge in
/// IosAppHooks.kt: Kotlin/Native cannot pass WebKit's "allow without trying app links" policy, Swift can.
final class InAppWebViewLinkBridge: NSObject, WebViewLinkBridge {
    func wrap(delegate: any WKNavigationDelegate) -> any WKNavigationDelegate {
        InAppWebViewDelegate(delegate)
    }
}

/// Loads every navigation inside the WebView instead of handing a universal link to an installed app (after
/// Google's sign-in, www.youtube.com/signin opened the YouTube app and left the WebView blank). The value is
/// WebKit's _WKNavigationActionPolicyAllowWithoutTryingAppLink, declared in WKNavigationDelegatePrivate.h as
/// WKNavigationActionPolicyAllow + 2. Every other callback goes to the Kotlin delegate unchanged.
/// Nonisolated: `responds(to:)` and `forwardingTarget(for:)` override NSObject's nonisolated methods.
nonisolated final class InAppWebViewDelegate: NSObject {
    private let inner: any WKNavigationDelegate

    init(_ inner: any WKNavigationDelegate) {
        self.inner = inner
    }

    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || inner.responds(to: aSelector)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        inner.responds(to: aSelector) ? inner : super.forwardingTarget(for: aSelector)
    }
}

extension InAppWebViewDelegate: WKNavigationDelegate {
    // The SDK declares the handler as main-actor; a plain closure type only "nearly matches" the requirement,
    // and an unmatched method is never exposed to Objective-C, so WebKit would not call it. The explicit
    // selector keeps it exposed either way.
    @objc(webView:decidePolicyForNavigationAction:decisionHandler:)
    @MainActor
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow)
    }
}

@main
struct SimpMusicApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        IosAppHooksKt.iosAppDidLaunch()
    }

    var body: some Scene {
        WindowGroup {
            RootShell()
                .onOpenURL { IosDeepLinksKt.handleIosUrl(url: $0.absoluteString) }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { IosAppHooksKt.iosAppDidBecomeActive() }
            if phase == .background { IosAppHooksKt.iosAppDidEnterBackground() }
        }
    }
}

struct ComposeRoot: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = MainViewControllerKt.MainViewController()
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--playback-smoke-test"), index + 1 < arguments.count {
            IosPlaybackSmokeTestKt.startIosPlaybackSmokeTest(url: arguments[index + 1])
        }
        #endif
        // The first activation can come before Koin exists; ask again once it does.
        IosAppHooksKt.iosAppDidBecomeActive()
        return controller
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

// MARK: - Native shell

/// State the native chrome shows, fed by Kotlin through `IosShellBridge`.
///
/// A class, not `@Observable`, because the listeners are Objective-C blocks installed once: they
/// write into `@Published` properties and SwiftUI redraws.
@MainActor
final class ShellModel: ObservableObject {
    static let shared = ShellModel()

    @Published var selection: String = "home"
    @Published var title: String = ""
    @Published var artist: String = ""
    @Published var artwork: String = ""
    @Published var isPlaying: Bool = false
    /// True on full-bleed screens (player, Wrapped), where the bar must not cover the content.
    @Published var chromeHidden: Bool = false

    private init() {
        IosShellBridge.shared.setSelectionListener(listener: { [weak self] id in
            Task { @MainActor in self?.selection = id }
        })
        IosShellBridge.shared.setNowPlayingListener(listener: { [weak self] title, artist, artwork, playing in
            Task { @MainActor in
                guard let self else { return }
                self.title = title
                self.artist = artist
                self.artwork = artwork
                self.isPlaying = playing
            }
        })
        IosShellBridge.shared.setChromeHiddenListener(listener: { [weak self] hidden in
            Task { @MainActor in self?.chromeHidden = hidden }
        })
    }

    func select(_ id: String) {
        selection = id
        IosShellBridge.shared.selectTab(id: id)
    }
}

/// Compose draws the screens; SwiftUI owns the chrome around them.
///
/// The bar is two separate glass pieces, as in iOS 26's Phone app: one capsule with the tabs and a
/// circle for search. `glassEffect` is UIKit's own Liquid Glass, so it refracts what Compose paints
/// underneath — the one thing Compose cannot do for itself, since it renders through Skia.
struct RootShell: View {
    @StateObject private var shell = ShellModel.shared

    var body: some View {
        VStack(spacing: 8) {
            ComposeRoot()
                .ignoresSafeArea(.container, edges: .top)
            if !shell.chromeHidden {
                if !shell.title.isEmpty {
                    MiniPlayerBar(shell: shell)
                }
                NativeTabBar(shell: shell)
            }
        }
        .padding(.bottom, 4)
        .background(Color(uiColor: .systemBackground))
        .animation(.snappy(duration: 0.28), value: shell.chromeHidden)
        .animation(.snappy(duration: 0.28), value: shell.title.isEmpty)
    }
}

/// The tab bar: an Inizio/Libreria capsule plus a search circle, the geometry of iOS 26's Phone app.
private struct NativeTabBar: View {
    @ObservedObject var shell: ShellModel

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                tab("home", "Inizio", "house.fill")
                tab("library", "Libreria", "square.stack.fill")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .glassEffect(.regular.interactive(true), in: .capsule)

            Button {
                shell.select("search")
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(shell.selection == "search" ? Color.accentColor : Color.primary)
                    .frame(width: 50, height: 50)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(true), in: .circle)
        }
        .padding(.horizontal, 16)
    }

    private func tab(_ id: String, _ title: String, _ symbol: String) -> some View {
        Button {
            shell.select(id)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(shell.selection == id ? Color.accentColor : Color.primary)
            .frame(minWidth: 86)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The mini player, above the bar, in the same glass. Tapping it opens Now Playing.
private struct MiniPlayerBar: View {
    @ObservedObject var shell: ShellModel

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: shell.artwork)) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.secondary.opacity(0.15)
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(shell.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(shell.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                IosShellBridge.shared.togglePlayPause()
            } label: {
                Image(systemName: shell.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .glassEffect(.regular.interactive(true), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture { IosShellBridge.shared.openNowPlaying() }
    }
}
