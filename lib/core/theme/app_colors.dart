import 'package:flutter/material.dart';

class AppColors {
  // Primary Brand Colors
  static const Color primary = Color(0xFFE93B3B); // Strong Red/Orange
  static const Color primaryDark = Color(0xFFA62A2A); // Darker Red for gradients
  static const Color secondary = Color(0xFF1A1A1A); // Secondary dark tone

  // Background Colors
  static const Color background = Color(0xFF0A0A0A); // Almost pure black
  static const Color surface = Color(0xFF141414); // Slightly lighter for cards
  static const Color surfaceLight = Color(0xFF1E1E1E); // Highlighting surface

  // Text Colors
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFF8E8E93); // Light gray
  static const Color textTertiary = Color(0xFF48484A); // Dark gray

  // Status Colors
  static const Color success = Color(0xFF34C759);
  static const Color error = Color(0xFFFF453A);
  static const Color warning = Color(0xFFFF9F0A);
  static const Color info = Color(0xFF0A84FF);

  // Overlay & Gradients
  static const Color overlay = Color(0x99000000); // 60% opacity black
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFFE93B3B),
      Color(0xFFC41E1E),
    ],
  );
  
  static const LinearGradient darkCardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
       Color(0xFF1E1E1E),
       Color(0xFF141414),
    ],
  );
}
