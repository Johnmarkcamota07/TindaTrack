import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart'
    show
        WidgetsFlutterBinding,
        WidgetsBinding,
        Widget,
        BuildContext,
        StatefulWidget,
        State,
        MediaQuery,
        TextScaler,
        SizedBox,
        runApp;
import 'package:material_ui/material_ui.dart' as material_ui;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toastification/toastification.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/di/service_locator.dart' show setupServiceLocator, sl;
import 'core/theme/app_theme.dart';
import 'core/utils/money_utils.dart';
import 'data/ai_interpreter.dart';
import 'data/sync/sync_coordinator.dart';
import 'data/sync/sync_startup_check.dart';
import 'data/sync/app_update_check.dart';
import 'presentation/screens/loading_screen.dart';
import 'presentation/screens/store_app.dart'
    show StoreApp; // ignore: unused_import, needed for type
import 'presentation/screens/sync_update_modal.dart';
import 'presentation/screens/app_update_modal.dart';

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

  SyncCoordinator? _syncCoordinator;
  SyncStartupCheck? _startupCheck;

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
    if (mounted) {
      // Ensure all async singletons are ready before accessing them.
      await sl.allReady();
      try {
        _syncCoordinator = sl<SyncCoordinator>();
        _syncCoordinator!.start();
      } catch (error) {
        // Sync is optional at startup; the POS must work without it.
        debugPrint('Sync coordinator startup failed: $error');
      }
      setState(() => _startupComplete = true);
      unawaited(_maybeShowSyncUpdateModal());
      unawaited(_maybeShowAppUpdateModal());
    }
  }

  Future<void> _maybeShowSyncUpdateModal() async {
    try {
      _startupCheck ??= sl<SyncStartupCheck>();
      final status = await _startupCheck!.evaluate();
      if (!mounted || !status.needed || status.reason == null) return;
      final navigator = material_ui.Navigator.of(context);
      await material_ui.showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SyncUpdateModal(
          pendingCount: status.pendingCount,
          reason: status.reason!,
          onSyncNow: () async {
            material_ui.Navigator.of(navigator.context).pop();
            try {
              _syncCoordinator ??= sl<SyncCoordinator>();
              await _syncCoordinator!.syncNow();
            } catch (error) {
              debugPrint('Manual sync failed: $error');
            }
          },
          onLater: () => material_ui.Navigator.of(navigator.context).pop(),
        ),
      );
    } catch (error) {
      // The modal is optional; never block app usage on a sync check failure.
      debugPrint('Sync startup check failed: $error');
    }
  }

  Future<void> _maybeShowAppUpdateModal() async {
    try {
      final check = await sl.getAsync<AppUpdateCheck>();
      final status = await check.evaluate();
      if (!mounted || !status.updateAvailable || status.latestVersion == null) return;
      final navigator = material_ui.Navigator.of(context);
      await material_ui.showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AppUpdateModal(
          status: status,
          onUpdate: () async {
            material_ui.Navigator.of(navigator.context).pop();
            if (status.downloadUrl != null) {
              try {
                await launchUrl(
                  Uri.parse(status.downloadUrl!),
                  mode: LaunchMode.externalApplication,
                );
              } catch (error) {
                // The modal is optional; never block app usage on a launch failure.
                debugPrint('Open update URL failed: $error');
              }
            }
          },
          onNotNow: () => material_ui.Navigator.of(navigator.context).pop(),
        ),
      );
    } catch (error) {
      // The modal is optional; never block app usage on an update check failure.
      debugPrint('App update check failed: $error');
    }
  }

  @override
  void dispose() {
    _syncCoordinator?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ToastificationWrapper(
    child: material_ui.MaterialApp(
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
    ),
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
