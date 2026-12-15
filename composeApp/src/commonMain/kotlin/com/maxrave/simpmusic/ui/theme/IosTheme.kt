package com.maxrave.simpmusic.ui.theme

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.unit.dp

/**
 * The iOS palette: Apple's own system colours instead of a Material tonal palette.
 *
 * Why this exists at all. [AppTheme] otherwise derives every colour from a seed through
 * MaterialKolor's `TonalSpot` style, which tints backgrounds, containers and outlines with the
 * seed's hue. That is the correct Material 3 behaviour and the wrong iOS one: UIKit surfaces are
 * near-neutral greys, tinting appears only on controls, and the accent is `systemBlue` unless the
 * user chose otherwise. On iPhone the tonal palette is the single loudest "this is an Android app"
 * signal after the font.
 *
 * Values follow Apple's HIG (systemBackground, secondarySystemBackground, separator, the label
 * ramp, systemBlue/Red/Green) converted to the Material roles this app actually reads. The app's
 * components are written against [ColorScheme], so mapping the roles is enough: no call site has
 * to change. Light and dark are separate schemes, exactly as `UIColor` has dynamic providers.
 *
 * Kept in commonMain rather than iosMain because [AppTheme] resolves the scheme before any
 * platform-specific code runs, and the values are plain Compose colours.
 *
 * When the user picked a custom accent ([accent] non-null), the neutrals still come from Apple's
 * palette — the surfaces stay near-neutral grey, as iOS expects — while the accent roles are
 * derived from that seed exactly as UIKit's tint colour would tint controls. A seed that is too
 * dark for dark mode is lifted, one too light for light mode is deepened, and `onPrimary` flips
 * to a dark ink when the accent itself is bright enough that white text would vanish.
 */
internal fun iosColorScheme(
    isDark: Boolean,
    accent: Color? = null,
): ColorScheme {
    val base = if (isDark) IosDarkScheme else IosLightScheme
    return if (accent == null) base else base.withAccent(accent, isDark)
}

private fun ColorScheme.withAccent(
    seed: Color,
    isDark: Boolean,
): ColorScheme {
    val lum = seed.luminance()
    val primary =
        if (isDark) {
            // Near-black seeds disappear on the OLED black background: lift them toward white.
            if (lum < 0.16f) {
                lerp(seed, Color.White, ((0.16f - lum) / 0.16f * 0.40f).coerceIn(0f, 0.45f))
            } else {
                seed
            }
        } else {
            // Very light seeds nearly vanish on white surfaces: deepen them toward black.
            if (lum > 0.40f) {
                lerp(seed, Color.Black, ((lum - 0.40f) / 0.60f * 0.38f).coerceIn(0f, 0.40f))
            } else {
                seed
            }
        }
    // WCAG crossover: white and black ink contrast equally around L ≈ 0.179.
    val onPrimary = if (primary.luminance() > 0.179f) Color(0xFF1C1C1E) else Color.White
    // Containers are the same hue pulled into the surface's tonal range, as Apple does for its
    // tinted fills (light blue fill / dark blue ink in light, inverted in dark).
    val primaryContainer =
        if (isDark) lerp(primary, Color.Black, 0.70f) else lerp(primary, Color.White, 0.80f)
    val onPrimaryContainer =
        if (isDark) lerp(primary, Color.White, 0.78f) else lerp(primary, Color.Black, 0.55f)
    val inversePrimary =
        if (isDark) lerp(primary, Color.Black, 0.28f) else lerp(primary, Color.White, 0.45f)
    return copy(
        primary = primary,
        onPrimary = onPrimary,
        primaryContainer = primaryContainer,
        onPrimaryContainer = onPrimaryContainer,
        inversePrimary = inversePrimary,
        surfaceTint = primary,
    )
}

/**
 * iOS corner radii for the Material shape roles.
 *
 * Material's default ramp (4/8/12/16/28dp) is not what UIKit uses: cards and sheets sit around
 * 10–14dp, alerts and large sheets at 14–26dp, and the very round 28dp "extra large" reads as a
 * Material chip. These are the radii Apple's own apps use, mapped onto the five roles the app
 * actually reads through [androidx.compose.material3.MaterialTheme.shapes].
 */
internal val iosShapes =
    Shapes(
        extraSmall = RoundedCornerShape(6.dp),
        small = RoundedCornerShape(10.dp),
        medium = RoundedCornerShape(14.dp),
        large = RoundedCornerShape(20.dp),
        extraLarge = RoundedCornerShape(28.dp),
    )

// Apple's system palette, light. Opacity-composited iOS colours (separator at 29%, secondary label
// at 60%) are pre-flattened over the surface they sit on: Compose blends an alpha colour per draw,
// which at these sizes produced separators that vanished on one background and doubled on another.
private val IosBlueLight = Color(0xFF007AFF)
private val IosRedLight = Color(0xFFFF3B30)
private val IosIndigoLight = Color(0xFF5E5CE6)
private val IosLabelLight = Color(0xFF000000)
private val IosSecondaryLabelLight = Color(0xFF6E6E73)
private val IosSeparatorLight = Color(0xFFC6C6C8)
private val IosGroupedLight = Color(0xFFF2F2F7)

private val IosLightScheme =
    lightColorScheme(
        primary = IosBlueLight,
        onPrimary = Color.White,
        primaryContainer = Color(0xFFD6E9FF),
        onPrimaryContainer = Color(0xFF003A66),
        inversePrimary = Color(0xFF66B2FF),
        secondary = IosSecondaryLabelLight,
        onSecondary = Color.White,
        secondaryContainer = Color(0xFFEFEFF4),
        onSecondaryContainer = Color(0xFF1C1C1E),
        tertiary = IosIndigoLight,
        onTertiary = Color.White,
        tertiaryContainer = Color(0xFFE5E4FF),
        onTertiaryContainer = Color(0xFF1F1D6B),
        background = IosGroupedLight,
        onBackground = IosLabelLight,
        surface = Color.White,
        onSurface = IosLabelLight,
        surfaceVariant = Color(0xFFEFEFF4),
        onSurfaceVariant = IosSecondaryLabelLight,
        surfaceTint = IosBlueLight,
        inverseSurface = Color(0xFF1C1C1E),
        inverseOnSurface = Color.White,
        error = IosRedLight,
        onError = Color.White,
        errorContainer = Color(0xFFFFE0DD),
        onErrorContainer = Color(0xFF7A0E08),
        outline = IosSeparatorLight,
        outlineVariant = Color(0xFFE5E5EA),
        scrim = Color.Black,
        surfaceBright = Color.White,
        surfaceDim = Color(0xFFE5E5EA),
        surfaceContainerLowest = Color.White,
        surfaceContainerLow = Color(0xFFF7F7FA),
        surfaceContainer = IosGroupedLight,
        surfaceContainerHigh = Color(0xFFE9E9EF),
        surfaceContainerHighest = Color(0xFFE0E0E7),
    )

// Apple's system palette, dark. systemBackground is pure black on OLED, the raised tiers are the
// system greys; systemBlue/Red brighten on dark, as UIKit's dynamic colours do.
private val IosBlueDark = Color(0xFF0A84FF)
private val IosRedDark = Color(0xFFFF453A)
private val IosIndigoDark = Color(0xFF5E5CE6)
private val IosLabelDark = Color(0xFFFFFFFF)
private val IosSecondaryLabelDark = Color(0xFF98989F)
private val IosSeparatorDark = Color(0xFF545458)

private val IosDarkScheme =
    darkColorScheme(
        primary = IosBlueDark,
        onPrimary = Color.White,
        primaryContainer = Color(0xFF00365C),
        onPrimaryContainer = Color(0xFFB3D9FF),
        inversePrimary = Color(0xFF007AFF),
        secondary = IosSecondaryLabelDark,
        onSecondary = Color.Black,
        secondaryContainer = Color(0xFF2C2C2E),
        onSecondaryContainer = Color(0xFFEBEBF5),
        tertiary = IosIndigoDark,
        onTertiary = Color.White,
        tertiaryContainer = Color(0xFF2B2A66),
        onTertiaryContainer = Color(0xFFE5E4FF),
        background = Color.Black,
        onBackground = IosLabelDark,
        surface = Color.Black,
        onSurface = IosLabelDark,
        surfaceVariant = Color(0xFF1C1C1E),
        onSurfaceVariant = IosSecondaryLabelDark,
        surfaceTint = IosBlueDark,
        inverseSurface = Color(0xFFF2F2F7),
        inverseOnSurface = Color(0xFF1C1C1E),
        error = IosRedDark,
        onError = Color.White,
        errorContainer = Color(0xFF6B1A14),
        onErrorContainer = Color(0xFFFFD9D6),
        outline = IosSeparatorDark,
        outlineVariant = Color(0xFF38383A),
        scrim = Color.Black,
        surfaceBright = Color(0xFF1C1C1E),
        surfaceDim = Color.Black,
        surfaceContainerLowest = Color.Black,
        surfaceContainerLow = Color(0xFF0C0C0D),
        surfaceContainer = Color(0xFF1C1C1E),
        surfaceContainerHigh = Color(0xFF2C2C2E),
        surfaceContainerHighest = Color(0xFF3A3A3C),
    )

