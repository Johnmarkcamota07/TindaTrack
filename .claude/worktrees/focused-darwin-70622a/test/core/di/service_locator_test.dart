import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/di/service_locator.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/data/store_service.dart';
import '../../support/test_store.dart';

class _TrackingInterpreter extends AIInterpreter {
  bool? initializedWith;

  @override
  bool initialize({required bool enabled}) {
    initializedWith = enabled;
    return enabled;
  }
}

void main() {
  useFfiDatabase();
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStore store;
  late AIInterpreter interpreter;

  setUp(() async {
    await sl.reset();
    store = TestStore.create();
    interpreter = _TrackingInterpreter();
  });

  tearDown(() async {
    await sl.reset();
    await store.dispose();
    interpreter.dispose();
  });

  test('registers one app service graph with injectable dependencies',
      () async {
    setupServiceLocator(
      databaseHelper: store.helper,
      aiInterpreter: interpreter,
    );
    setupServiceLocator(); // Startup setup is safe to call more than once.

    expect(sl<AIInterpreter>(), same(interpreter));
    expect(sl<StoreService>(), same(sl<StoreService>()));
    expect(sl<StoreService>().dbHelper, same(store.helper));
    await sl<StoreService>().setAIEnabled(true);
    expect((interpreter as _TrackingInterpreter).initializedWith, isTrue);
  });
}
