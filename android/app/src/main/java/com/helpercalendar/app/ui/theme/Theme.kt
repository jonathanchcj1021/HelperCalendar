package com.helpercalendar.app.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

object AppTheme {
    val header = Color(0xFF123524)
    val accent = Color(0xFF1F7A4D)
    val background = Color.White
    val card = Color(0xFFF4FAF6)
    val dayIdle = Color(0xFFEEF5F0)
    val text = Color(0xFF102016)
    val muted = Color(0xFF3D5346)
    val warning = Color(0xFF7A4B12)
    val warningBackground = Color(0xFFFFF7E8)
    val cooked = Color(0xFFE8F6EE)

    val title = TextStyle(fontSize = 28.sp, fontWeight = FontWeight.Bold, color = Color.White)
    val heading = TextStyle(fontSize = 22.sp, fontWeight = FontWeight.Bold, color = text)
    val body = TextStyle(fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = text)
    val caption = TextStyle(fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = muted)
}

private val LightColors = lightColorScheme(
    primary = AppTheme.header,
    secondary = AppTheme.accent,
    background = AppTheme.background,
    surface = AppTheme.background,
    onPrimary = Color.White,
    onBackground = AppTheme.text,
    onSurface = AppTheme.text,
)

@Composable
fun HelperCalendarTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = LightColors,
        content = content,
    )
}
