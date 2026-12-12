package com.maxrave.simpmusic.ios

import com.maxrave.simpmusic.ui.shell.IosShell

/**
 * The Objective-C surface of [IosShell], for Swift.
 *
 * Kotlin/Native exports an `object` as `IosShellBridge.shared`, so `SimpMusicApp.swift` calls
 * `IosShellBridge.shared.selectTab(id:)` and installs the selection listener with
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
}
