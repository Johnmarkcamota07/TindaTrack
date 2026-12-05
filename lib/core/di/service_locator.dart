import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/ai_interpreter.dart';
import '../../data/database/database_helper.dart';
import '../../data/store_analytics.dart';
import '../../data/store_service.dart';
import '../../data/sync/device_identity.dart';
import '../../data/sync/sync_coordinator.dart';
import '../../data/sync/sync_engine.dart';
import '../../data/sync/sync_outbox.dart';
import '../../data/sync/sync_startup_check.dart';
import '../../data/sync/app_update_check.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// App-wide dependency container. Tests can reset it and supply test doubles.
final sl = GetIt.instance;

void setupServiceLocator({
  DatabaseHelper? databaseHelper,
  AIInterpreter? aiInterpreter,
  SharedPreferences? sharedPreferences,
  PackageInfo? packageInfo,
}) {
  if (!sl.isRegistered<DatabaseHelper>()) {
    sl.registerSingleton<DatabaseHelper>(
      databaseHelper ?? DatabaseHelper.instance,
    );
  }
  if (!sl.isRegistered<SharedPreferences>()) {
    if (sharedPreferences != null) {
      sl.registerSingleton<SharedPreferences>(sharedPreferences);
    } else {
      sl.registerLazySingletonAsync<SharedPreferences>(
        SharedPreferences.getInstance,
      );
    }
  }
  if (!sl.isRegistered<AIInterpreter>()) {
    sl.registerSingleton<AIInterpreter>(aiInterpreter ?? AIInterpreter());
  }
  if (!sl.isRegistered<StoreService>()) {
    sl.registerLazySingleton<StoreService>(
      () => StoreService.withDependencies(
        helper: sl<DatabaseHelper>(),
        aiInterpreter: sl<AIInterpreter>(),
      ),
    );
  }
  if (!sl.isRegistered<StoreAnalyticsService>()) {
    sl.registerLazySingleton<StoreAnalyticsService>(
      () => StoreAnalyticsService(sl<DatabaseHelper>()),
    );
  }
  if (!sl.isRegistered<DeviceIdentity>()) {
    sl.registerLazySingletonAsync<DeviceIdentity>(
      () async {
        final prefs = sharedPreferences ?? sl<SharedPreferences>();
        return DeviceIdentity(prefs);
      },
    );
  }
  if (!sl.isRegistered<SyncOutbox>()) {
    sl.registerLazySingletonAsync<SyncOutbox>(
      () async => SyncOutbox(sl<DatabaseHelper>(), sl<DeviceIdentity>()),
    );
  }
  if (!sl.isRegistered<SyncTransport>()) {
    sl.registerLazySingleton<SyncTransport>(
      () => HttpSyncTransport(
        // TODO: point at the deployed sync endpoint once the backend exists.
        endpointUrl: 'https://example.com/sync',
      ),
    );
  }
  if (!sl.isRegistered<SyncEngine>()) {
    sl.registerLazySingletonAsync<SyncEngine>(
      () async => SyncEngine(outbox: sl<SyncOutbox>(), transport: sl<SyncTransport>()),
    );
  }
  if (!sl.isRegistered<SyncCoordinator>()) {
    sl.registerLazySingletonAsync<SyncCoordinator>(
      () async => SyncCoordinator(engine: sl<SyncEngine>()),
    );
  }
  if (!sl.isRegistered<SyncStartupCheck>()) {
    sl.registerLazySingletonAsync<SyncStartupCheck>(
      () async => SyncStartupCheck(outbox: sl<SyncOutbox>(), coordinator: sl<SyncCoordinator>()),
    );
  }

  // App update check - uses GitHub Releases API
  if (!sl.isRegistered<AppUpdateCheck>()) {
    sl.registerLazySingletonAsync<AppUpdateCheck>(
      () async {
        final info = packageInfo ?? await PackageInfo.fromPlatform();
        return AppUpdateCheck(
          currentVersion: info.version,
          endpointUrl: 'https://api.github.com/repos/Johnmarkcamota07/TindaTrack/releases/latest',
        );
      },
    );
  }
}
