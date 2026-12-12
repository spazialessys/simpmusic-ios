package com.maxrave.simpmusic.ui.shell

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
     * Four primitives rather than a data class on purpose: a type declared here lives in composeApp,
     * which the Xcode app links but does not export, so Swift could not name it. Strings and a Bool
     * cross the Objective-C bridge as themselves.
     */
    var onNowPlayingChanged: ((String, String, String, Boolean) -> Unit)? = null

    /**
     * Installed by Swift: true while the graph shows a full-bleed screen (the player, Wrapped), where
     * the native bar must get out of the way. Compose already hides its own bar at that point.
     */
    var onChromeHiddenChanged: ((Boolean) -> Unit)? = null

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
        isPlaying: Boolean,
    ) {
        onNowPlayingChanged?.invoke(title, artist, artwork, isPlaying)
    }

    fun reportChromeHidden(hidden: Boolean) {
        onChromeHiddenChanged?.invoke(hidden)
    }
}
