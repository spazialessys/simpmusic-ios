package com.maxrave.simpmusic.ui.shell

import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp

/**
 * The seam between the native iOS shell and the Compose navigation graph.
 *
 * SimpMusic draws its own bottom bar in Compose, and on iPhone that bar is what makes the app read as
 * an Android port: it animates, folds and paints its own glass instead of behaving like a `UITabBar`.
 * The plan is to hand the bar to SwiftUI, where iOS 26 draws real Liquid Glass around it, and keep the
 * screens in Compose. That needs exactly two things crossing the boundary:
 *
 * - Swift → Compose: "the user picked this tab" ([selectTab]).
 * - Compose → Swift: "the graph is showing this tab" ([reportSelection]), so the native bar can
 *   highlight it — including when the app navigated on its own, from a deep link or a back gesture.
 *
 * Ids are strings, not enums, because this is the one place where Kotlin/Native's Objective-C export
 * is involved: a `String` crosses cleanly, while a sealed class would need a bridge for every case.
 * [TAB_HOME], [TAB_SEARCH], [TAB_LIBRARY], [TAB_MIX] and [TAB_ANALYTICS] are the whole vocabulary.
 *
 * Both callbacks are main-thread only, as UIKit requires; nothing here suspends.
 */
object IosShell {
    const val TAB_HOME = "home"
    const val TAB_SEARCH = "search"
    const val TAB_LIBRARY = "library"
    const val TAB_MIX = "mix"
    const val TAB_ANALYTICS = "analytics"

    /** Installed by `App()`: navigates the shared graph to the tab with this id. */
    var onTabSelected: ((String) -> Unit)? = null

    /** Installed by Swift: receives the id of the tab the graph is showing. */
    var onSelectionChanged: ((String) -> Unit)? = null

    /** Installed by `App()`: opens the Now Playing screen from the native mini player. */
    var onOpenNowPlaying: (() -> Unit)? = null

    /** Installed by `App()`: play/pause from the native mini player. */
    var onPlayPause: (() -> Unit)? = null

    /**
     * Installed by Swift: the native mini player's content, pushed on every change.
     *
     * Five primitives rather than a data class on purpose: a type declared here lives in composeApp,
     * which the Xcode app links but does not export, so Swift could not name it. Strings and a Bool
     * cross the Objective-C bridge as themselves. The last string is the song's animated artwork
     * (Apple Music's or a Spotify canvas), empty when it has none; the mini player plays it with
     * AVPlayer, so the cover moves there exactly as it does in the player.
     */
    var onNowPlayingChanged: ((String, String, String, String, Boolean) -> Unit)? = null

    /**
     * Installed by Swift: the Liquid Glass slider's value, 0 (clear) to 1 (tinted).
     *
     * The slider used to reach only Compose's own glass, because it is drawn from
     * [com.maxrave.simpmusic.ui.component.LiquidGlassLook]; the native bar is UIKit's and has to be
     * told separately. Pushed from `LiquidGlassLook`'s setter, so the bar thins and frosts while the
     * thumb is still being dragged rather than on release.
     */
    var onGlassTintChanged: ((String) -> Unit)? = null

    /**
     * Installed by Swift: the app's resolved accent colour, as `RRGGBB`.
     *
     * The native tab bar sits outside Compose, so it cannot read [MaterialTheme.colorScheme] and
     * used to stay system blue while the rest of the app followed the user's custom theme colour.
     * [com.maxrave.simpmusic.ui.theme.AppTheme] pushes the resolved `primary` here on every change.
     */
    var onAccentColorChanged: ((String) -> Unit)? = null

    /**
     * Installed by Swift: true while the graph shows a full-bleed screen (the player, Wrapped), where
     * the native bar must get out of the way. Compose already hides its own bar at that point.
     */
    var onChromeHiddenChanged: ((Boolean) -> Unit)? = null

    /**
     * Installed by Swift: the tabs the bar should show, in order, as a comma-separated list.
     *
     * A string rather than a `List<String>` because Kotlin/Native hands a Kotlin list to Swift as an
     * untyped `NSArray`; five fixed ids do not deserve a bridge class for each. Search is one of
     * them — the bar draws it as its own circle, as iOS 26 does — so Swift only has to know the ids.
     */
    var onTabsChanged: ((String) -> Unit)? = null

    /**
     * How much the native chrome (mini player + tab bar) takes at the bottom, in dp, pushed by Swift
     * after every layout.
     *
     * Compose draws underneath the bar — it has to: `glassEffect` only refracts what UIKit composites
     * below it, and a bar sitting on a slice of plain background reads as a grey slab instead of
     * glass. Nothing is taken away from the Compose view for it; instead the screens add this to the
     * bottom of what scrolls, so content can pass under the glass and still come to rest above it.
     */
    var bottomInset by mutableFloatStateOf(0f)
        private set

    fun selectTab(id: String) {
        onTabSelected?.invoke(id)
    }

    fun reportSelection(id: String) {
        onSelectionChanged?.invoke(id)
    }

    fun openNowPlaying() {
        onOpenNowPlaying?.invoke()
    }

    fun togglePlayPause() {
        onPlayPause?.invoke()
    }

    fun reportNowPlaying(
        title: String,
        artist: String,
        artwork: String,
        canvasUrl: String,
        isPlaying: Boolean,
    ) {
        onNowPlayingChanged?.invoke(title, artist, artwork, canvasUrl, isPlaying)
    }

    fun reportChromeHidden(hidden: Boolean) {
        onChromeHiddenChanged?.invoke(hidden)
    }

    fun reportBottomInset(dp: Float) {
        bottomInset = dp
    }

    fun reportTabs(entries: List<Pair<String, String>>) {
        onTabsChanged?.invoke(entries.joinToString(",") { (id, label) -> "$id|$label" })
    }

    /** The Liquid Glass slider's value; see [onGlassTintChanged]. */
    fun reportGlassTint(value: Float) {
        // Sent as text on purpose: a Float in a Kotlin function type reaches Swift as a boxed
        // KotlinFloat, and the exact boxing differs between Xcode versions; a String crosses as a
        // String and Swift parses it back.
        onGlassTintChanged?.invoke(value.toString())
    }

    /** The resolved accent colour, "RRGGBB"; see [onAccentColorChanged]. */
    fun reportAccentColor(hex: String) {
        onAccentColorChanged?.invoke(hex)
    }
}

/**
 * [IosShell.bottomInset] as dp, for the screens that build their own padding instead of taking the
 * graph's `PaddingValues` (Home's list is the one). Zero everywhere but iOS.
 */
val LocalIosBottomInset = compositionLocalOf { 0.dp }
