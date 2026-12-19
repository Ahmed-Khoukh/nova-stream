import 'package:flutter/material.dart';

/// Cinema Dark Color Palette for NovaStream IPTV
/// Designed specifically for OLED TVs and high-contrast 10-foot readability.
class AppColors {
  AppColors._();

  // Canvas & Backgrounds
  static const Color background = Color(0xFF0B0C10); // Pitch OLED black
  static const Color surface = Color(0xFF14161D); // Card container dark
  static const Color surfaceHighlight = Color(0xFF202430); // Focused card fill
  static const Color surfaceTranslucent = Color(0xCC14161D); // Glass OSD overlay

  // Accent & Brand Colors
  static const Color primary = Color(0xFF6366F1); // Electric Indigo for TV Focus glow
  static const Color primaryVariant = Color(0xFF4F46E5);
  static const Color secondary = Color(0xFFE50914); // Cinema Red for LIVE badge
  static const Color accentCyan = Color(0xFF00E5FF); // High-contrast highlight

  // Text & Typography
  static const Color textPrimary = Color(0xFFF8FAFC); // Crisp white
  static const Color textSecondary = Color(0xFF94A3B8); // Muted slate for metadata
  static const Color textTertiary = Color(0xFF64748B); // Dark slate

  // System States
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);

  // Focus Glow Gradient
  static const List<Color> focusGlow = [
    Color(0xFF6366F1),
    Color(0xFF818CF8),
  ];
}
