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
/// The capsule answers to one hand-rolled gesture instead of a row of buttons: a tap selects the
/// tab under the finger, while a horizontal drag scrubs the selection pill along the row, the way
/// WhatsApp's iOS 26 bar does. The pill is its own Liquid Glass lens riding on the bar's glass (the
/// bar's glass and the tabs' look are unchanged): it follows the finger frame by frame, highlights
/// and tints the tab nearest to its centre, ticks with a selection haptic at every crossing, and
/// springs onto the destination when released.
private struct NativeTabBar: View {
    @ObservedObject var shell: ShellModel
    @Environment(\.colorScheme) private var colorScheme

    /// The tabs row inside the capsule, measured so the pill can be laid out in equal slots.
    @State private var rowSize: CGSize = .zero
    /// Where the finger first touched, in the row's coordinates; nil when no touch is active.
    @State private var touchStartX: CGFloat?
    /// The pill's centre at the moment the drag began, so it moves relative to where it was.
    @State private var dragOriginCenter: CGFloat = 0
    /// The pill's centre while dragging; nil at rest, when the pill rests on the active tab's slot.
    @State private var dragCenter: CGFloat?
    /// True once the touch has moved past the tap threshold.
    @State private var isDragging = false
    /// True from touch-down to release, whether the finger then taps or drags. On iOS 27
    /// `DragGesture(minimumDistance: 0)` reports the touch only once the finger moves, so this is
    /// the signal that lets the pill swell on contact instead of on the first dragged point.
    @State private var isPressing = false

    private let pillInset: CGFloat = 2
    private let dragThreshold: CGFloat = 8

    var body: some View {
        let pill = shell.tabs.filter { $0.id != "search" }
        let search = shell.tabs.first { $0.id == "search" }
        let slot = pill.isEmpty ? 0 : rowSize.width / CGFloat(pill.count)
        let activeIndex = pill.firstIndex { $0.id == shell.selection }
        let highlightIndex: Int? = {
            if let x = dragCenter, slot > 0, !pill.isEmpty {
                return nearestIndex(to: x, slot: slot, count: pill.count)
            }
            // Under a finger, the lens sits on the slot being touched, not on the old selection.
            if isPressing || touchStartX != nil, let x = touchStartX, slot > 0, !pill.isEmpty {
                return slotIndex(at: x, slot: slot, count: pill.count)
            }
            return activeIndex
        }()
        let highlightId = highlightIndex.map { pill[$0].id } ?? ""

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
                if slot > 0, let index = highlightIndex {
                    let center = dragCenter ?? ((CGFloat(index) + 0.5) * slot)
                    tabPill(at: center, slot: slot)
                }
            }
            // Touch-down, for the swell: the long press never fires (its duration is infinite), it
            // only tracks the press, so the pill starts growing the instant the row is touched.
            // It sits before the drag gesture so the drag keeps priority once the finger moves.
            .onLongPressGesture(
                minimumDuration: .infinity,
                maximumDistance: .infinity,
                perform: {},
                onPressingChanged: { pressing in
                    isPressing = pressing
                }
            )
            .gesture(tabGesture(pill: pill, slot: slot))
            .sensoryFeedback(.selection, trigger: highlightId)
            // The capsule takes what the circle leaves, as the Phone app's does, so the bar reads as
            // one wide piece of glass rather than a pill floating in the middle.
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .glassEffect(shell.glass(for: colorScheme).interactive(true), in: .capsule)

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

    /// The selection pill: a Liquid Glass lens a little darker on dark glass (a little brighter on
    /// light glass) than the bar, so it reads as a lens resting on it. Its material still follows
    /// the Settings slider through `ShellModel.glass(for:)`.
    private var pillGlass: Glass {
        let base = shell.glass(for: colorScheme)
        return colorScheme == .dark
            ? base.tint(Color.black.opacity(0.28))
            : base.tint(Color.white.opacity(0.55))
    }

    @ViewBuilder
    private func tabPill(at center: CGFloat, slot: CGFloat) -> some View {
        let restingWidth = max(slot - pillInset * 2, 1)
        // The whole capsule's height, padding included: the swollen lens is measured against the
        // bar it has to outgrow, not against the row of labels sitting inside it.
        let barHeight = rowSize.height + 12
        // A near-circle a little taller than the bar, the bubble the bar's lens becomes under a
        // finger in iOS 26's Phone/WhatsApp bars, instead of the resting slot-wide capsule.
        let swollenDiameter = max(barHeight * 1.22, 1)
        // A finger anywhere on the row (tap or drag) swells the lens from touch-down.
        let pressed = isPressing || touchStartX != nil
        let width = pressed ? swollenDiameter : restingWidth
        let height = pressed ? swollenDiameter : rowSize.height
        Color.clear
            .frame(width: width, height: height)
            .glassEffect(pillGlass, in: Capsule())
            // Down, the lens swells the way UIKit's interactive glass does under a finger: it
            // outgrows the capsule it sits in, so its rim breaks past the bar's edge, and the
            // extra height refracts a taller slice of the row underneath. Only the pill grows; the
            // bar and its tabs keep the size they always had. With equal width and height a
            // Capsule is a circle, which is the bubble the reference shows.
            .offset(x: center - width / 2)
            // While the finger is down the pill is pinned to it (no animation); at rest and on
            // release the spring carries it onto the slot, so a release snaps and a tap glides.
            .animation(
                dragCenter == nil ? Animation.spring(response: 0.34, dampingFraction: 0.78) : nil,
                value: center
            )
            // Low damping on purpose: the lens overshoots and settles back, which is what sells
            // the glass as elastic rather than as a plain scaling rectangle.
            .animation(.spring(response: 0.26, dampingFraction: 0.62), value: pressed)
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

    /// Tap picks the slot under the finger; a drag past `dragThreshold` hands the pill to the finger.
    private func tabGesture(pill: [NativeTab], slot: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard !pill.isEmpty, slot > 0 else { return }
                if touchStartX == nil {
                    touchStartX = value.startLocation.x
                    let active = pill.firstIndex { $0.id == shell.selection }
                    let resting = active.map { (CGFloat($0) + 0.5) * slot } ?? value.startLocation.x
                    dragOriginCenter = clampCenter(resting, slot: slot)
                }
                if !isDragging, abs(value.translation.width) >= dragThreshold {
                    isDragging = true
                }
                if isDragging {
                    dragCenter = clampCenter(dragOriginCenter + value.translation.width, slot: slot)
                }
            }
            .onEnded { value in
                defer {
                    touchStartX = nil
                    dragCenter = nil
                    isDragging = false
                    isPressing = false
                }
                guard !pill.isEmpty, slot > 0 else { return }
                let wasDragging = isDragging
                let index: Int
                if wasDragging, let center = dragCenter {
                    index = nearestIndex(to: center, slot: slot, count: pill.count)
                } else {
                    index = slotIndex(at: value.startLocation.x, slot: slot, count: pill.count)
                }
                // Always report the tap, including on the tab that is already selected: tapping
                // the active tab (Home, Library, ...) while standing on one of its subpages is
                // how iOS returns to that tab's root, and Compose can only do that if it hears
                // the tap. Selecting the same tab at its root is a no-op there.
                shell.select(pill[index].id)
            }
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
