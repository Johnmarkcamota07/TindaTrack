import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const Color deepGreen = Color(0xFF063A34);
  static const Color nearBlackGreen = Color(0xFF082321);
  static const Color mint = Color(0xFF11C9A0);
  static const Color mintLight = Color(0xFFDDF7EF);
  static const Color canvas = Color(0xFFF3F8F6);
  static const Color ink = Color(0xFF102C29);
  static const Color muted = Color(0xFF6A817C);
  static const Color border = Color(0xFFE3ECE8);
  static const Color softSurface = Color(0xFFEAF5F1);
  static const Color accentOrange = Color(0xFFF0A34A);
  static const Color errorRed = Color(0xFFC84444);
  static const Color navItemForeground = Color(0xFFE0ECE8);
  static const Color posSelected = Color(0xFF08745D);
  static const Color inStockGreen = Color(0xFF25856F);
  static const Color warmTint = Color(0xFFFFF2DD);
  static const Color warmTintStrong = Color(0xFFFFF4E6);
  static const Color errorTint = Color(0xFFFFEFED);
  static const Color softRedTint = Color(0xFFFFE7E4);
  static const Color chartGrid = Color(0xFFE6EFEB);
  static const Color chartTrack = Color(0xFFE5EEEA);
  static const Color chartToday = Color(0xFFB9CBC4);
  static const Color aiCardBorder = Color(0xFFC8EAE0);
  static const Color heroGradientEnd = Color(0xFF0D6252);
  static const double pageInset = 16;
  static const double cardRadius = 18;
  static const double navigationBarHeight = 78;
  static const double posButtonSize = 72;
  static const double posNavigationSpacer = posButtonSize / 2;
  static const double navigationLayerHeight =
      navigationBarHeight + posNavigationSpacer;

  static const String headingFont = 'Poppins';
  static const String bodyFont = 'OpenSans';

  static final ThemeData lightTheme = ThemeData(
    useMaterial3: true,
    fontFamily: bodyFont,
    brightness: Brightness.light,
    scaffoldBackgroundColor: canvas,
    colorScheme: ColorScheme.fromSeed(
      seedColor: mint,
      brightness: Brightness.light,
      primary: deepGreen,
      onPrimary: Colors.white,
      secondary: mint,
      onSecondary: nearBlackGreen,
      error: errorRed,
      surface: Colors.white,
      onSurface: ink,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: deepGreen,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      titleTextStyle: TextStyle(
        fontFamily: headingFont,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: Colors.white,
        letterSpacing: -.2,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cardRadius),
      ),
      shadowColor: const Color(0x14062F2A),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: deepGreen,
      indicatorColor: mint,
      elevation: 8,
      height: 72,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 10,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? nearBlackGreen
              : softSurface,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 20,
          color: states.contains(WidgetState.selected)
              ? nearBlackGreen
              : softSurface,
        ),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: mint,
      foregroundColor: nearBlackGreen,
      elevation: 2,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: deepGreen,
        foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: headingFont,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: mint, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      labelStyle: const TextStyle(color: muted),
      hintStyle: const TextStyle(color: muted),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontFamily: headingFont,
        fontSize: 28,
        fontWeight: FontWeight.w800,
        color: ink,
      ),
      headlineMedium: TextStyle(
        fontFamily: headingFont,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      titleLarge: TextStyle(
        fontFamily: headingFont,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      bodyLarge: TextStyle(fontSize: 16, color: ink),
      bodyMedium: TextStyle(fontSize: 14, color: ink),
      bodySmall: TextStyle(fontSize: 12, color: muted),
      labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
    ),
  );
}
