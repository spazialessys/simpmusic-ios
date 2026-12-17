import SwiftUI
import Combine
import WebKit
import AVFoundation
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

/// One tab of the native bar.
///
/// The id is the vocabulary Kotlin speaks (`IosShell.TAB_*`); the title arrives with it, already in
/// the user's language, so no label is duplicated here. Only the SF Symbol is this side's business.
struct NativeTab: Identifiable, Equatable {
    let id: String
    let title: String

    var symbol: String {
        switch id {
        case "home": return "house.fill"
        case "library": return "square.stack.fill"
        case "mix": return "sparkles"
        case "analytics": return "chart.bar.xaxis"
        case "search": return "magnifyingglass"
        default: return "circle"
        }
    }

    /// Shown until Kotlin's first report lands, and if it never does.
    static let fallback = [
        NativeTab(id: "home", title: "Home"),
        NativeTab(id: "library", title: "Library"),
        NativeTab(id: "search", title: "Search"),
    ]

    /// "id|label,id|label" in bar order, as IosShellBridge.setTabsListener delivers it.
    static func parse(_ csv: String) -> [NativeTab] {
        csv.split(separator: ",").compactMap { entry in
            let parts = entry.split(separator: "|", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            return NativeTab(id: String(parts[0]), title: String(parts[1]))
        }
    }
}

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
    /// The song's animated artwork (Apple Music's, or a Spotify canvas): an MP4/HLS URL, empty when
    /// the song has none. The mini player loops it, the way Apple Music's pill does.
    @Published var canvasUrl: String = ""
    @Published var isPlaying: Bool = false
    /// True on full-bleed screens (player, Wrapped), where the bar must not cover the content.
    @Published var chromeHidden: Bool = false
    /// The tabs to show, in order, as pushed by the graph.
    @Published var tabs: [NativeTab] = NativeTab.fallback
    /// The Settings slider's Liquid Glass value, 0 (clear) to 1 (tinted); 0.5 is the stock look.
    @Published var glassTint: Float = 0.5
    /// The Compose theme's resolved accent, "RRGGBB"; empty until the first report lands.
    @Published var accentHex: String = ""

    /// The accent the native bar paints the selected tab with, matching the Compose UI.
    var accentColor: Color {
        guard accentHex.count == 6, let rgb = UInt32(accentHex, radix: 16) else {
            return Color.accentColor
        }
        return Color(
            red: Double((rgb >> 16) & 0xFF) / 255.0,
            green: Double((rgb >> 8) & 0xFF) / 255.0,
            blue: Double(rgb & 0xFF) / 255.0
        )
    }

    private init() {
        IosShellBridge.shared.setSelectionListener(listener: { [weak self] id in
            Task { @MainActor in self?.selection = id }
        })
        IosShellBridge.shared.setNowPlayingListener(listener: { [weak self] title, artist, artwork, canvas, playing in
            Task { @MainActor in
                guard let self else { return }
                self.title = title
                self.artist = artist
                self.artwork = artwork
                self.canvasUrl = canvas
                // Kotlin's Boolean crosses as a boxed KotlinBoolean, not a Swift Bool.
                self.isPlaying = playing.boolValue
            }
        })
        IosShellBridge.shared.setGlassTintListener(listener: { [weak self] tint in
            // The bridge sends the slider as text: a Kotlin Float in a function type crosses as a
            // boxed KotlinFloat, a String always arrives as a Swift String.
            Task { @MainActor in self?.glassTint = Float(tint) ?? 0.5 }
        })
        IosShellBridge.shared.setAccentColorListener(listener: { [weak self] hex in
            Task { @MainActor in self?.accentHex = hex }
        })
        IosShellBridge.shared.setChromeHiddenListener(listener: { [weak self] hidden in
            Task { @MainActor in self?.chromeHidden = hidden.boolValue }
        })
        IosShellBridge.shared.setTabsListener(listener: { [weak self] csv in
            Task { @MainActor in
                let tabs = NativeTab.parse(csv)
                if !tabs.isEmpty { self?.tabs = tabs }
            }
        })
    }

    func select(_ id: String) {
        selection = id
        IosShellBridge.shared.selectTab(id: id)
    }

    /// The glass the chrome draws with, at the Settings slider's value.
    ///
    /// iOS has no opacity knob on `Glass`: the material's thickness is the knob (`clear` against
    /// `regular`), and above the midpoint the tint is what frosts the pane, the same way iOS's Tinted
    /// setting reads. The slider snaps to 0.5, so the stock look is easy to land on again.
    func glass(for colorScheme: ColorScheme) -> Glass {
        let tint = glassTint
        if tint < 0.45 { return .clear }
        let frost = Double(max(0, (tint - 0.5) / 0.5))
        guard frost > 0.01 else { return .regular }
        // White at either end: on dark glass Apple's tint milks a black pane grey, on light glass it
        // closes toward white. Dark needs less of it to read as frosted.
        let strength = colorScheme == .dark ? 0.22 : 0.5
        return .regular.tint(Color.white.opacity(frost * strength))
    }
}

/// Compose draws the screens; SwiftUI owns the chrome around them.
///
/// The bar is two separate glass pieces, as in iOS 26's Phone app: one capsule with the tabs and a
/// circle for search. `glassEffect` is UIKit's own Liquid Glass, so it refracts what Compose paints
/// underneath — the one thing Compose cannot do for itself, since it renders through Skia.
///
/// Which is why the chrome is an overlay, not a row under the content: over a plain background iOS's
/// glass is a grey slab with a bright rim, and only what lies behind it makes it read as glass. The
/// height it covers goes back to Compose (IosShellBridge.setBottomInset) so screens keep their last
/// row clear of it.
struct RootShell: View {
    @StateObject private var shell = ShellModel.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            ComposeRoot()
                .ignoresSafeArea(.container)
            if !shell.chromeHidden {
                VStack(spacing: 8) {
                    if !shell.title.isEmpty {
                        MiniPlayerBar(shell: shell)
                    }
                    NativeTabBar(shell: shell)
                }
                .padding(.bottom, 4)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // The extra 8 clears the capsule's own margin, so a row of artwork does not
                    // graze it while scrolling.
                    IosShellBridge.shared.setBottomInset(points: Double(height) + 8)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.28), value: shell.chromeHidden)
        .animation(.snappy(duration: 0.28), value: shell.title.isEmpty)
        .onChange(of: shell.chromeHidden) { _, hidden in
            if hidden { IosShellBridge.shared.setBottomInset(points: 0) }
        }
    }
}

/// The tab bar: a capsule of tabs plus a search circle, the geometry of iOS 26's Phone app. Which
/// tabs sit in the capsule comes from the graph, since Mix and Analytics come and go with the user's
/// settings; Search always rides outside it, as its own circle.
///
/// Each tab is hit by a transparent UIKit touch surface, so the pill swells on touch-down and,
/// once the finger is on the selected pill, can be dragged across the row. The resting pill is a
/// capsule behind the labels; under a finger it becomes a Liquid Glass lens above them, free to
/// outgrow the capsule and to refract the icons and text it covers.
private struct NativeTabBar: View {
    @ObservedObject var shell: ShellModel
    @Environment(\.colorScheme) private var colorScheme

    /// The tabs row inside the capsule, measured so the pill can be laid out in equal slots.
    @State private var rowSize: CGSize = .zero
    /// The tab held under the finger, if any: the pill swells on it from touch-down.
    @State private var pressIndex: Int?
    /// The pill's centre while it is being dragged; nil when it is not following a finger.
    @State private var dragCenter: CGFloat?
    /// Where the pill sat when the scrub began, so the bubble travels by the finger's
    /// displacement from where it first touched the pill instead of snapping to the finger.
    @State private var dragOriginCenter: CGFloat?
    /// The x where the current touch began, in the row's coordinates.
    @State private var touchStartX: CGFloat?
    /// True only when that touch began on the selected pill: a drag that starts anywhere else
    /// must not scrub the bar.
    @State private var canScrub = false
    /// True once the touch that began on the pill has moved past the scrub threshold.
    @State private var isScrubbing = false

    private let pillInset: CGFloat = 2
    private let scrubThreshold: CGFloat = 6

    var body: some View {
        let pill = shell.tabs.filter { $0.id != "search" }
        let search = shell.tabs.first { $0.id == "search" }
        let slot = pill.isEmpty ? 0 : rowSize.width / CGFloat(pill.count)
        let activeIndex = pill.firstIndex { $0.id == shell.selection }
        let highlightIndex: Int? = {
            if let x = dragCenter, slot > 0, !pill.isEmpty {
                return nearestIndex(to: x, slot: slot, count: pill.count)
            }
            return pressIndex ?? activeIndex
        }()
        let highlightId = highlightIndex.map { pill[$0].id } ?? ""
        let pressed = pressIndex != nil || isScrubbing

        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(pill) { tab in
                    tabLabel(for: tab, isHighlighted: tab.id == highlightId)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                rowSize = size
            }
            .background(alignment: .leading) {
                if slot > 0, let index = activeIndex {
                    // At rest the selection is a quiet capsule behind the labels, so the active
                    // tab stays crisp. Under a finger it fades out in favour of the lens above.
                    tabPill(
                        at: (CGFloat(index) + 0.5) * slot,
                        slot: slot,
                        pressed: false
                    )
                    .opacity(pressed ? 0 : 1)
                }
            }
            // Under a finger the pill turns into a lens above the labels: only there can Liquid
            // Glass bend what it covers (the icons and the row's text), the way the reference
            // bubble refracts and magnifies the tabs underneath it.
            .overlay(alignment: .leading) {
                if slot > 0, let index = highlightIndex {
                    tabPill(
                        at: dragCenter ?? ((CGFloat(index) + 0.5) * slot),
                        slot: slot,
                        pressed: pressed
                    )
                    .opacity(pressed ? 1 : 0)
                }
            }
            // UIKit sees the touch the moment the finger lands, which is what swells the pill;
            // SwiftUI's DragGesture on iOS 27 would only report it once the finger moved.
            .overlay {
                TabTouchSurface(
                    onBegan: { x in began(at: x, pill: pill, slot: slot) },
                    onMoved: { x in moved(to: x, pill: pill, slot: slot) },
                    onEnded: { x in ended(at: x, pill: pill, slot: slot) },
                    onCancelled: { cancelTouch() }
                )
            }
            .sensoryFeedback(.selection, trigger: highlightId)
            // The capsule takes what the circle leaves, as the Phone app's does, so the bar reads as
            // one wide piece of glass rather than a pill floating in the middle.
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            // The bar's glass is its own background layer, not a modifier on the view that carries
            // the pill: glassEffect clips what it wraps, and the swollen lens has to break past the
            // capsule's rim. As a background it stays behind the pill, which is never clipped.
            .background {
                Color.clear
                    .glassEffect(shell.glass(for: colorScheme).interactive(true), in: .capsule)
            }

            if let search {
                Button {
                    shell.select(search.id)
                } label: {
                    Image(systemName: search.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(shell.selection == search.id ? shell.accentColor : Color.primary)
                        .frame(width: 50, height: 50)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(shell.glass(for: colorScheme).interactive(true), in: .circle)
            }
        }
        .padding(.horizontal, 16)
    }

    /// The selection pill: a Liquid Glass lens a little brighter than the bar in dark mode (a
    /// little more frosted in light mode), so it reads as a lens resting on it rather than as a
    /// hole. Its material still follows the Settings slider through `ShellModel.glass(for:)`.
    private var pillGlass: Glass {
        let base = shell.glass(for: colorScheme)
        return colorScheme == .dark
            ? base.tint(Color.white.opacity(0.08))
            : base.tint(Color.white.opacity(0.45))
    }

    @ViewBuilder
    private func tabPill(at center: CGFloat, slot: CGFloat, pressed: Bool) -> some View {
        let restingWidth = max(slot - pillInset * 2, 1)
        // The whole capsule's height, padding included: the swollen lens is measured against the
        // bar it has to outgrow, not against the row of labels sitting inside it.
        let barHeight = rowSize.height + 12
        // The bubble the reference lens becomes under a finger: about 1.4x the bar's height, and
        // at least as wide as a slot so it overlaps the neighbours it refracts, capped so it
        // stays a bubble on wider slots. With equal width and height a Capsule is a circle.
        let circle = max(barHeight * 1.42, 1)
        let swollenWidth = max(circle, min(slot * 1.18, barHeight * 1.72))
        let width = pressed ? swollenWidth : restingWidth
        let height = pressed ? circle : rowSize.height
        Color.clear
            .frame(width: width, height: height)
            .glassEffect(pillGlass, in: Capsule())
            // The lens's own rim: the system rim is faint at this size, while the reference
            // bubble has a bright edge that stays visible where it crosses the bar's border.
            .overlay {
                ZStack {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: .white.opacity(pressed ? 0.85 : 0.70), location: 0.00),
                                    .init(color: .white.opacity(0.10), location: 0.45),
                                    .init(color: .white.opacity(pressed ? 0.55 : 0.50), location: 1.00),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: pressed ? 1.2 : 1
                        )
                    if pressed {
                        // Prismatic fringe around the swollen lens: the chromatic edge the
                        // reference glass shows while it bends what lies underneath.
                        Capsule()
                            .strokeBorder(
                                AngularGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.00),
                                        .init(color: .cyan.opacity(0.50), location: 0.07),
                                        .init(color: .clear, location: 0.16),
                                        .init(color: .clear, location: 0.30),
                                        .init(color: .yellow.opacity(0.38), location: 0.39),
                                        .init(color: .clear, location: 0.48),
                                        .init(color: .pink.opacity(0.36), location: 0.59),
                                        .init(color: .clear, location: 0.70),
                                        .init(color: .cyan.opacity(0.42), location: 0.82),
                                        .init(color: .clear, location: 0.94),
                                    ],
                                    center: .center,
                                    angle: .degrees(-30)
                                ),
                                lineWidth: 1.5
                            )
                            .blendMode(.plusLighter)
                            .opacity(colorScheme == .dark ? 0.9 : 0.5)
                    }
                }
            }
            .shadow(
                color: .black.opacity(pressed ? 0.35 : 0.30),
                radius: pressed ? 8 : 5,
                y: pressed ? 3 : 2
            )
            // Down, the lens swells the way UIKit's interactive glass does under a finger: it
            // outgrows the capsule it sits in, so its rim breaks past the bar's edge, and the
            // extra height refracts a taller slice of the row underneath. Only the pill grows; the
            // bar and its tabs keep the size they always had.
            .offset(x: center - width / 2)
            .allowsHitTesting(false)
    }

    private func tabLabel(for tab: NativeTab, isHighlighted: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: tab.symbol)
                .font(.system(size: 20, weight: .semibold))
            Text(tab.title)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(isHighlighted ? shell.accentColor : Color.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            shell.select(tab.id)
        }
    }

    // MARK: Touch handling

    /// The finger landed: swell the lens on the tab under it and remember where the touch began.
    /// Only a touch that lands on the selected pill may then drag it.
    private func began(at x: CGFloat, pill: [NativeTab], slot: CGFloat) {
        guard slot > 0, !pill.isEmpty else { return }
        let index = slotIndex(at: x, slot: slot, count: pill.count)
        canScrub = pill.firstIndex { $0.id == shell.selection } == index
        touchStartX = x
        dragOriginCenter = (CGFloat(index) + 0.5) * slot
        isScrubbing = false
        dragCenter = nil
        withAnimation(.spring(response: 0.26, dampingFraction: 0.62)) {
            pressIndex = index
        }
    }

    private func moved(to x: CGFloat, pill: [NativeTab], slot: CGFloat) {
        guard let start = touchStartX, let origin = dragOriginCenter, slot > 0 else { return }
        if !isScrubbing, canScrub, abs(x - start) >= scrubThreshold {
            isScrubbing = true
        }
        if isScrubbing {
            // No animation here: the lens has to sit under the finger frame by frame. It moves
            // by the finger's travel from the touch point, so crossing the threshold never
            // makes it jump to the finger.
            dragCenter = clampCenter(origin + (x - start), slot: slot)
        }
    }

    private func ended(at x: CGFloat, pill: [NativeTab], slot: CGFloat) {
        guard let start = touchStartX, slot > 0, !pill.isEmpty else {
            cancelTouch()
            return
        }
        let scrubbed = isScrubbing
        let center = dragCenter
        let travelled = abs(x - start) >= scrubThreshold
        let index: Int
        if scrubbed, let center {
            index = nearestIndex(to: center, slot: slot, count: pill.count)
        } else if !travelled {
            // A tap, including on the tab that is already selected: Compose uses that second tap
            // to return to the tab's root.
            index = slotIndex(at: start, slot: slot, count: pill.count)
        } else {
            // A drag that began off the pill: it must not change the selection.
            withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) { resetTouch() }
            return
        }
        let id = pill[index].id
        // A scrub that never reached another tab (or came back to the one it started from) is
        // not a tap: it only settles back and must not pop the current tab to its root.
        if scrubbed, index == slotIndex(at: start, slot: slot, count: pill.count) {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) { resetTouch() }
            return
        }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
            resetTouch()
            shell.select(id)
        }
    }

    private func cancelTouch() {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) { resetTouch() }
    }

    private func resetTouch() {
        touchStartX = nil
        dragOriginCenter = nil
        pressIndex = nil
        dragCenter = nil
        canScrub = false
        isScrubbing = false
    }

    private func clampCenter(_ x: CGFloat, slot: CGFloat) -> CGFloat {
        guard slot > 0 else { return x }
        let half = slot / 2
        return min(max(x, half), max(half, rowSize.width - half))
    }

    private func slotIndex(at x: CGFloat, slot: CGFloat, count: Int) -> Int {
        let raw = Int((x / slot).rounded(.down))
        return min(max(raw, 0), max(count - 1, 0))
    }

    private func nearestIndex(to x: CGFloat, slot: CGFloat, count: Int) -> Int {
        let raw = Int(((x - slot / 2) / slot).rounded())
        return min(max(raw, 0), max(count - 1, 0))
    }
}

/// A transparent touch surface over the tab row.
///
/// UIKit delivers `touchesBegan` the moment the finger lands, while SwiftUI's
/// `DragGesture(minimumDistance: 0)` on iOS 27 only reports the touch once the finger has moved.
/// The bar needs the former to swell the pill on contact, and the raw touches to scrub it.
private struct TabTouchSurface: UIViewRepresentable {
    let onBegan: @MainActor (CGFloat) -> Void
    let onMoved: @MainActor (CGFloat) -> Void
    let onEnded: @MainActor (CGFloat) -> Void
    let onCancelled: @MainActor () -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = true
        view.isAccessibilityElement = false
        view.onBegan = onBegan
        view.onMoved = onMoved
        view.onEnded = onEnded
        view.onCancelled = onCancelled
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onBegan = onBegan
        view.onMoved = onMoved
        view.onEnded = onEnded
        view.onCancelled = onCancelled
    }

    final class TouchView: UIView {
        var onBegan: (@MainActor (CGFloat) -> Void)?
        var onMoved: (@MainActor (CGFloat) -> Void)?
        var onEnded: (@MainActor (CGFloat) -> Void)?
        var onCancelled: (@MainActor () -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onBegan?(touch.location(in: self).x)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onMoved?(touch.location(in: self).x)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onEnded?(touch.location(in: self).x)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            onCancelled?()
        }
    }
}

/// The mini player, above the bar, in the same glass. Tapping it opens Now Playing.
private struct MiniPlayerBar: View {
    @ObservedObject var shell: ShellModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 12) {
            MiniArtwork(shell: shell)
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
        .glassEffect(
            shell.glass(for: colorScheme).interactive(true),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .padding(.horizontal, 16)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture { IosShellBridge.shared.openNowPlaying() }
    }
}

/// The mini player's cover: the song's animated artwork when it has one, the still otherwise.
///
/// The URL is the one the player itself plays (`nowPlayingScreenData.canvasData.url`), so a track
/// whose cover moves in the player moves here too, as Apple Music's pill does. Muted — the sound is
/// Compose's player, this is only the picture.
private struct MiniArtwork: View {
    @ObservedObject var shell: ShellModel

    var body: some View {
        if !shell.canvasUrl.isEmpty, let url = URL(string: shell.canvasUrl) {
            LoopingVideo(url: url, isPlaying: shell.isPlaying)
                .id(shell.canvasUrl)
        } else {
            AsyncImage(url: URL(string: shell.artwork)) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.secondary.opacity(0.15)
            }
        }
    }
}

/// A silent video looping in a `UIView`, for the animated cover.
private struct LoopingVideo: UIViewRepresentable {
    let url: URL
    let isPlaying: Bool

    func makeUIView(context: Context) -> LoopingPlayerView {
        LoopingPlayerView(url: url, playing: isPlaying)
    }

    func updateUIView(_ view: LoopingPlayerView, context: Context) {
        // The caller puts an id on this view, so a new URL arrives as a new view; only play/pause
        // changes in place.
        view.setPlaying(isPlaying)
    }
}

private final class LoopingPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?

    init(url: URL, playing: Bool) {
        super.init(frame: .zero)
        if let layer = layer as? AVPlayerLayer {
            layer.videoGravity = .resizeAspectFill
            layer.player = player
        }
        player.isMuted = true
        // A canvas is shorter than the song and animated artwork loops by nature: loop it rather
        // than freeze on the last frame.
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        setPlaying(playing)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // SwiftUI's clipShape does not reach an AVPlayerLayer reliably; round the layer itself so the
        // video takes the artwork's rounded corners.
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
    }

    func setPlaying(_ playing: Bool) {
        if playing {
            player.play()
        } else {
            player.pause()
        }
    }
}
