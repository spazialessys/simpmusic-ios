package com.maxrave.simpmusic.ios

import com.maxrave.simpmusic.ui.shell.IosShell

/**
 * The Objective-C surface of [IosShell], for Swift.
 *
 * Kotlin/Native exports an `object` as `IosShellBridge.shared`, so `SimpMusicApp.swift` calls
 * `IosShellBridge.shared.selectTab(id:)` and installs the listeners with
 * `IosShellBridge.shared.setSelectionListener { ... }`.
 *
 * Kept in :iosFramework rather than :composeApp because that module's `iosMain` is the exported
 * framework surface (composeApp is linked in but not exported), the same reason MainViewController
 * and IosAppHooks live here.
 */
object IosShellBridge {
    fun selectTab(id: String) = IosShell.selectTab(id)

    /** Pass nil to detach, e.g. when the SwiftUI hierarchy goes away. */
    fun setSelectionListener(listener: ((String) -> Unit)?) {
        IosShell.onSelectionChanged = listener
    }

    /** title, artist, artwork URL, animated-artwork URL, isPlaying. */
    fun setNowPlayingListener(listener: ((String, String, String, String, Boolean) -> Unit)?) {
        IosShell.onNowPlayingChanged = listener
    }

    /** 0 (clear) to 1 (tinted): the Settings Liquid Glass slider, for the native bar's glass. */
    fun setGlassTintListener(listener: ((String) -> Unit)?) {
        IosShell.onGlassTintChanged = listener
    }

    /** "RRGGBB": the app's resolved accent colour, for the native bar's selected tab. */
    fun setAccentColorListener(listener: ((String) -> Unit)?) {
        IosShell.onAccentColorChanged = listener
    }

    fun setChromeHiddenListener(listener: ((Boolean) -> Unit)?) {
        IosShell.onChromeHiddenChanged = listener
    }

    /** Height of the native chrome at the bottom, in points (one point is one dp). */
    fun setBottomInset(points: Double) {
        IosShell.reportBottomInset(points.toFloat())
    }

    /** "id|label,id|label" in bar order; see IosShell.onTabsChanged. */
    fun setTabsListener(listener: ((String) -> Unit)?) {
        IosShell.onTabsChanged = listener
    }

    fun openNowPlaying() = IosShell.openNowPlaying()

    fun togglePlayPause() = IosShell.togglePlayPause()
}
