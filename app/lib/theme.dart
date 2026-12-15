import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// All colours of the Vigil design in one place.
class VigilColors {
  static const ground = Color(0xFFF4F5F1); // page background
  static const ink = Color(0xFF14201C); // main text
  static const muted = Color(0xFF56625C); // secondary text
  static const line = Color(0xFFE3E6DF); // card borders
  static const green = Color(0xFF17473A); // brand green
  static const greenMid = Color(0xFF20594A);
  static const greenSoft = Color(0xFF2A6B57);
  static const mint = Color(0xFF8ED3B4);
  static const mintText = Color(0xFFCFE6DC);
  static const safeBg = Color(0xFFE3F2EA);
  static const safeText = Color(0xFF1F7A5C);
  static const sos = Color(0xFFC2410C); // emergency orange
  static const sosDark = Color(0xFFA8380A);
  static const sosText = Color(0xFFFFE3D6);
}

/// Headline font (Bricolage Grotesque), falling back to the body font if it is unavailable.
TextStyle display(double size, {Color color = VigilColors.ink, FontWeight weight = FontWeight.w700}) {
  try {
    return GoogleFonts.getFont('Bricolage Grotesque',
        fontSize: size, fontWeight: weight, color: color, letterSpacing: -0.5);
  } catch (_) {
    return GoogleFonts.plusJakartaSans(fontSize: size, fontWeight: weight, color: color);
  }
}

class VigilTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      // Use the font family name only, so the theme works with any google_fonts version
      fontFamily: GoogleFonts.plusJakartaSans().fontFamily,
      colorScheme: ColorScheme.fromSeed(seedColor: VigilColors.green, surface: VigilColors.ground),
      scaffoldBackgroundColor: VigilColors.ground,
    );
  }
}
