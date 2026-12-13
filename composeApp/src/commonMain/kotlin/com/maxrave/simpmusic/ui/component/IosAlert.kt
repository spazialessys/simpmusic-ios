package com.maxrave.simpmusic.ui.component

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.BasicAlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.maxrave.simpmusic.ui.theme.LocalIsDarkTheme
import com.maxrave.simpmusic.ui.theme.typo

/**
 * An alert drawn the way iOS 26 draws one: a translucent rounded card with the title and message
 * centred, and every action a full-width capsule stacked under them instead of two text buttons on
 * one row.
 *
 * The card is deliberately not a `MaterialTheme` surface: iOS alerts sit *over* the app, dimmed but
 * visible through them, and Material's opaque `surfaceContainer` would read as a small grey page.
 * The tint is the single place that changes with the theme, so both modes keep the same geometry.
 *
 * [content] is for the alert's own body — options, a text field — and is placed between the message
 * and the buttons. It scrolls on its own; the title and the buttons stay put.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun IosAlertDialog(
    onDismissRequest: () -> Unit,
    title: String,
    dismissLabel: String,
    confirmLabel: String,
    onConfirm: () -> Unit,
    modifier: Modifier = Modifier,
    message: String? = null,
    confirmEnabled: Boolean = true,
    content: (@Composable ColumnScope.() -> Unit)? = null,
) {
    val dark = LocalIsDarkTheme.current
    // #2C2C2E is iOS's alert fill in dark mode; light alerts are a near-white sheet. The alpha is
    // what keeps the blurred app visible through the card, as UIVisualEffectView does.
    val cardColor = if (dark) Color(0xFF2C2C2E).copy(alpha = 0.92f) else Color(0xFFF7F7F7).copy(alpha = 0.96f)
    val hairline = if (dark) Color.White.copy(alpha = 0.10f) else Color.Black.copy(alpha = 0.08f)

    BasicAlertDialog(
        onDismissRequest = onDismissRequest,
        properties =
            DialogProperties(
                usePlatformDefaultWidth = false,
                dismissOnClickOutside = true,
                dismissOnBackPress = true,
            ),
        modifier = modifier,
    ) {
        Column(
            modifier =
                Modifier
                    .padding(horizontal = 44.dp)
                    .widthIn(max = 300.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(28.dp))
                    .background(cardColor)
                    .border(BorderStroke(0.5.dp, hairline), RoundedCornerShape(28.dp))
                    .padding(horizontal = 16.dp, vertical = 20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = title,
                style =
                    typo().titleMedium.copy(
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 17.sp,
                    ),
                color = MaterialTheme.colorScheme.onSurface,
                textAlign = TextAlign.Center,
            )
            if (message != null) {
                Spacer(Modifier.height(6.dp))
                Text(
                    text = message,
                    style = typo().bodySmall.copy(fontSize = 13.sp),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center,
                )
            }
            if (content != null) {
                Spacer(Modifier.height(14.dp))
                content()
            }
            Spacer(Modifier.height(18.dp))
            // Dismiss first, confirm last: iOS stacks the primary action at the bottom, where the
            // thumb lands.
            IosAlertButton(
                label = dismissLabel,
                onClick = onDismissRequest,
                filled = false,
            )
            Spacer(Modifier.height(8.dp))
            IosAlertButton(
                label = confirmLabel,
                onClick = onConfirm,
                filled = true,
                enabled = confirmEnabled,
            )
        }
    }
}

/** One capsule of an iOS 26 alert: translucent by default, tinted when it is the primary action. */
@Composable
private fun IosAlertButton(
    label: String,
    onClick: () -> Unit,
    filled: Boolean,
    enabled: Boolean = true,
) {
    val dark = LocalIsDarkTheme.current
    val accent = MaterialTheme.colorScheme.primary
    val fill =
        when {
            !enabled -> if (dark) Color.White.copy(alpha = 0.06f) else Color.Black.copy(alpha = 0.03f)
            filled -> accent
            dark -> Color.White.copy(alpha = 0.14f)
            else -> Color.Black.copy(alpha = 0.06f)
        }
    val ink =
        when {
            !enabled -> MaterialTheme.colorScheme.onSurface.copy(alpha = 0.35f)
            filled -> MaterialTheme.colorScheme.onPrimary
            else -> MaterialTheme.colorScheme.onSurface
        }
    Box(
        modifier =
            Modifier
                .fillMaxWidth()
                .height(44.dp)
                .clip(CircleShape)
                .background(fill)
                .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = typo().bodyLarge.copy(fontSize = 16.sp, fontWeight = FontWeight.Medium),
            color = ink,
            maxLines = 1,
        )
    }
}

/**
 * One choice of an alert's list: a label and a selection circle on the trailing edge, the row the
 * height of a table cell.
 *
 * The circle is a plain shape rather than Material's [androidx.compose.material3.RadioButton]: the
 * Material one draws a ripple and a 20dp ring that sits too large next to iOS's 22pt control, and
 * these lists are read at a glance.
 */
@Composable
fun IosAlertOptionRow(
    text: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leading: (@Composable () -> Unit)? = null,
) {
    val dark = LocalIsDarkTheme.current
    Row(
        modifier =
            modifier
                .fillMaxWidth()
                .heightIn(min = 44.dp)
                .clip(RoundedCornerShape(10.dp))
                .clickable(onClick = onClick)
                .padding(horizontal = 6.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        leading?.let {
            it()
            Spacer(Modifier.width(10.dp))
        }
        Text(
            text = text,
            style = typo().bodyMedium.copy(fontSize = 15.sp),
            color = MaterialTheme.colorScheme.onSurface,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Spacer(Modifier.width(10.dp))
        SelectionCircle(selected = selected, dark = dark)
    }
}

/** The 22pt circle of the alert's lists: hollow, filled with the accent and a white dot when on. */
@Composable
private fun SelectionCircle(
    selected: Boolean,
    dark: Boolean,
) {
    val accent = MaterialTheme.colorScheme.primary
    Box(
        modifier = Modifier.size(22.dp),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier =
                Modifier
                    .size(22.dp)
                    .clip(CircleShape)
                    .border(
                        width = if (selected) 0.dp else 1.5.dp,
                        color = if (dark) Color.White.copy(alpha = 0.32f) else Color.Black.copy(alpha = 0.22f),
                        shape = CircleShape,
                    ).background(if (selected) accent else Color.Transparent),
        )
        if (selected) {
            Box(
                modifier =
                    Modifier
                        .size(8.dp)
                        .clip(CircleShape)
                        .background(Color.White),
            )
        }
    }
}

/**
 * The alert's text field: a filled rounded box with the label as its placeholder, the way the iOS
 * alert asks for a code or a name. Material's outlined field with its floating label is the wrong
 * shape for a 300pt card.
 */
@Composable
fun IosAlertTextField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    isError: Boolean,
    modifier: Modifier = Modifier,
    singleLine: Boolean = true,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
) {
    val dark = LocalIsDarkTheme.current
    val shape = RoundedCornerShape(10.dp)
    BasicTextField(
        value = value,
        onValueChange = onValueChange,
        singleLine = singleLine,
        keyboardOptions = keyboardOptions,
        textStyle =
            typo().bodyMedium.copy(
                fontSize = 15.sp,
                color = MaterialTheme.colorScheme.onSurface,
            ),
        cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
        modifier =
            modifier
                .fillMaxWidth()
                .clip(shape)
                .background(if (dark) Color(0xFF1C1C1E) else Color.White)
                .border(
                    BorderStroke(
                        0.5.dp,
                        if (isError) MaterialTheme.colorScheme.error else Color.Transparent,
                    ),
                    shape,
                ).padding(horizontal = 12.dp, vertical = 12.dp),
        decorationBox = { inner ->
            Box {
                if (value.isEmpty()) {
                    Text(
                        text = placeholder,
                        style = typo().bodyMedium.copy(fontSize = 15.sp),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                    )
                }
                inner()
            }
        },
    )
}

/** The alert's option list: the rows given in [content], capped so the card never outgrows the screen. */
@Composable
fun IosAlertOptionList(
    modifier: Modifier = Modifier,
    content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit,
) {
    LazyColumn(
        modifier =
            modifier
                .fillMaxWidth()
                .heightIn(max = 320.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
        content = content,
    )
}

/** Items helper so call sites do not import the lazy DSL for a plain list. */
fun androidx.compose.foundation.lazy.LazyListScope.iosAlertOptions(
    count: Int,
    itemContent: @Composable (Int) -> Unit,
) {
    itemsIndexed(List(count) { it }) { index, _ -> itemContent(index) }
}
