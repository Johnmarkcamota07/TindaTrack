import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/di/service_locator.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/money_utils.dart';
import 'data/ai_interpreter.dart';
import 'presentation/screens/loading_screen.dart';
import 'presentation/screens/store_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  setupServiceLocator();
  runApp(const TindaTrackApp());
}

class TindaTrackApp extends StatefulWidget {
  const TindaTrackApp({super.key});

  @override
  State<TindaTrackApp> createState() => _TindaTrackAppState();
}

class _TindaTrackAppState extends State<TindaTrackApp> {
  bool _startupComplete = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_prepareStartup());
    });
  }

  Future<void> _prepareStartup() async {
    final startedAt = DateTime.now();
    try {
      final preferences = await SharedPreferences.getInstance();
      MoneyUtils.setCurrencySymbol(
        preferences.getString(MoneyUtils.currencyPreferenceKey) ?? '₱',
      );
      await sl<AIInterpreter>().setResponseLanguage(
        preferences.getString(AIInterpreter.languagePreferenceKey) ??
            AIInterpreter.defaultResponseLanguage,
        persist: false,
      );
    } catch (error, stackTrace) {
      // Keep core POS startup available when optional preferences or AI assets fail.
      debugPrint('Optional startup setup failed: $error\n$stackTrace');
    }

    const minimumLoadingTime = Duration(milliseconds: 1400);
    final elapsed = DateTime.now().difference(startedAt);
    if (elapsed < minimumLoadingTime) {
      await Future<void>.delayed(minimumLoadingTime - elapsed);
    }
    if (mounted) setState(() => _startupComplete = true);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TindaTrack',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    builder: (context, child) {
      final mediaQuery = MediaQuery.of(context);
      final widthScale = (mediaQuery.size.width / 390)
          .clamp(0.9, 1.18)
          .toDouble();
      return MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: _ResponsiveTextScaler(mediaQuery.textScaler, widthScale),
        ),
        child: child ?? const SizedBox.shrink(),
      );
    },
    home: _startupComplete ? const StoreApp() : const TindaLoadingScreen(),
  );
}

/// Scales app text gently with screen width while retaining the system scaler.
class _ResponsiveTextScaler extends TextScaler {
  const _ResponsiveTextScaler(this.systemScaler, this.widthScale);

  final TextScaler systemScaler;
  final double widthScale;

  @override
  double scale(double fontSize) => systemScaler.scale(fontSize * widthScale);

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is _ResponsiveTextScaler &&
      other.systemScaler == systemScaler &&
      other.widthScale == widthScale;

  @override
  int get hashCode => Object.hash(systemScaler, widthScale);
}
