import 'package:get_it/get_it.dart';

import '../../data/ai_interpreter.dart';
import '../../data/database/database_helper.dart';
import '../../data/store_analytics.dart';
import '../../data/store_service.dart';

/// App-wide dependency container. Tests can reset it and supply test doubles.
final sl = GetIt.instance;

void setupServiceLocator({
  DatabaseHelper? databaseHelper,
  AIInterpreter? aiInterpreter,
}) {
  if (!sl.isRegistered<DatabaseHelper>()) {
    sl.registerSingleton<DatabaseHelper>(
      databaseHelper ?? DatabaseHelper.instance,
    );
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
}
