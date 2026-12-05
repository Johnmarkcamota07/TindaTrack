import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:tindatrack/data/sync/app_update_check.dart';

@GenerateMocks([http.Client])
import 'app_update_check_test.mocks.dart';

void main() {
  group('AppUpdateCheck', () {
    late MockClient mockHttpClient;

    setUp(() {
      mockHttpClient = MockClient();
    });

    test('evaluate returns updateAvailable=false when server returns non-200', () async {
      when(mockHttpClient.get(
        any,
        headers: anyNamed('headers'),
      )).thenAnswer((_) async => http.Response('Not Found', 404));

      final check = AppUpdateCheck(
        currentVersion: '1.0.0',
        endpointUrl: 'https://example.com/version',
        httpClient: mockHttpClient,
      );

      final status = await check.evaluate();

      expect(status.updateAvailable, isFalse);
      expect(status.currentVersion, '1.0.0');
      expect(status.latestVersion, isNull);
    });

    test('evaluate returns updateAvailable=false when server version is older', () async {
      when(mockHttpClient.get(
        any,
        headers: anyNamed('headers'),
      ))
          .thenAnswer((_) async => http.Response(
                '{"version": "1.0.0", "changelog": "- fixed bug"}',
                200,
              ));

      final check = AppUpdateCheck(
        currentVersion: '1.0.3',
        endpointUrl: 'https://example.com/version',
        httpClient: mockHttpClient,
      );

      final status = await check.evaluate();

      expect(status.updateAvailable, isFalse);
      expect(status.currentVersion, '1.0.3');
      expect(status.latestVersion, '1.0.0');
    });

    test('evaluate returns updateAvailable=true when server version is newer', () async {
      when(mockHttpClient.get(
        any,
        headers: anyNamed('headers'),
      ))
          .thenAnswer((_) async => http.Response(
                '{"version": "1.0.4", "changelog": "- modified ...\\n- fixed ..."}',
                200,
              ));

      final check = AppUpdateCheck(
        currentVersion: '1.0.3',
        endpointUrl: 'https://example.com/version',
        httpClient: mockHttpClient,
      );

      final status = await check.evaluate();

      expect(status.updateAvailable, isTrue);
      expect(status.currentVersion, '1.0.3');
      expect(status.latestVersion, '1.0.4');
      expect(status.changelog, '- modified ...\n- fixed ...');
      expect(status.isCritical, isFalse);
    });

    test('evaluate returns updateAvailable=true with critical flag', () async {
      when(mockHttpClient.get(
        any,
        headers: anyNamed('headers'),
      ))
          .thenAnswer((_) async => http.Response(
                '{"version": "2.0.0", "changelog": "- security fix", "critical": true, "download_url": "https://play.store/app"}',
                200,
              ));

      final check = AppUpdateCheck(
        currentVersion: '1.0.3',
        endpointUrl: 'https://example.com/version',
        httpClient: mockHttpClient,
      );

      final status = await check.evaluate();

      expect(status.updateAvailable, isTrue);
      expect(status.isCritical, isTrue);
      expect(status.downloadUrl, 'https://play.store/app');
    });

    test('evaluate handles network error gracefully', () async {
      when(mockHttpClient.get(
        any,
        headers: anyNamed('headers'),
      ))
          .thenThrow(Exception('Network error'));

      final check = AppUpdateCheck(
        currentVersion: '1.0.0',
        endpointUrl: 'https://example.com/version',
        httpClient: mockHttpClient,
      );

      final status = await check.evaluate();

      expect(status.updateAvailable, isFalse);
      expect(status.currentVersion, '1.0.0');
    });

    test('evaluate handles malformed JSON gracefully', () async {
      when(mockHttpClient.get(
        any,
        headers: anyNamed('headers'),
      ))
          .thenAnswer((_) async => http.Response('not json', 200));

      final check = AppUpdateCheck(
        currentVersion: '1.0.0',
        endpointUrl: 'https://example.com/version',
        httpClient: mockHttpClient,
      );

      final status = await check.evaluate();

      expect(status.updateAvailable, isFalse);
    });

    test('evaluate handles missing version field gracefully', () async {
      when(mockHttpClient.get(
        any,
        headers: anyNamed('headers'),
      ))
          .thenAnswer((_) async => http.Response('{"changelog": "fixes"}', 200));

      final check = AppUpdateCheck(
        currentVersion: '1.0.0',
        endpointUrl: 'https://example.com/version',
        httpClient: mockHttpClient,
      );

      final status = await check.evaluate();

      expect(status.updateAvailable, isFalse);
    });
  });
}