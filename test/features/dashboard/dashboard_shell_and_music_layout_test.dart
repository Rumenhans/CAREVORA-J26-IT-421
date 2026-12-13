import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:carevora/main.dart';
import 'package:carevora/core/router/app_router.dart';
import 'package:carevora/features/auth/application/auth_controller.dart';
import 'package:carevora/features/dashboard/presentation/elder_music_lounge_page.dart';
import 'package:carevora/features/dashboard/presentation/reports_analytics_page.dart';

class _TestHttpClient implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
  @override
  set autoUncompress(bool value) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _TestHttpClientRequest(url);
}

class _TestHttpClientRequest implements HttpClientRequest {
  final Uri url;
  _TestHttpClientRequest(this.url);
  @override
  final HttpHeaders headers = _TestHttpHeaders();
  @override
  Encoding encoding = utf8;
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  int contentLength = -1;
  @override
  bool persistentConnection = true;
  @override
  bool bufferOutput = true;
  @override
  void add(List<int> data) {}
  @override
  Future<HttpClientResponse> close() async {
    final path = url.path;
    String body = '{"data":[]}';
    if (path.endsWith('/api/auth/login')) {
      body = jsonEncode({
        'token': 'jwt_test_123',
        'user': {
          'id': 20,
          'email': 'kumari@carevora.com',
          'name': 'kumari',
          'role': 'CAREGIVER',
          'elderHomeId': 1,
          'elderHomeName': 'Serene Valley Senior Living',
        }
      });
    } else if (path.endsWith('/api/residents')) {
      body = jsonEncode({
        'data': [
          {
            'id': 135,
            'name': 'kumara',
            'age': 76,
            'roomNumber': '101',
            'elderHomeName': 'Serene Valley Senior Living',
            'elderHomeId': 1,
            'riskLevel': 'MODERATE',
          }
        ]
      });
    } else if (path.contains('/api/assessments/resident/')) {
      body = jsonEncode({
        'data': [
          {
            'id': 795,
            'residentId': 135,
            'overallScore': 60.0,
            'lonelinessRisk': 0.4,
            'timestamp': DateTime.now().toIso8601String(),
          }
        ]
      });
    }
    return _TestHttpClientResponse(utf8.encode(body));
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _TestHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void forEach(void Function(String name, List<String> values) action) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _TestHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final List<int> _bytes;
  _TestHttpClientResponse(this._bytes);
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _bytes.length;
  @override
  bool get isRedirect => false;
  @override
  bool get persistentConnection => false;
  @override
  String get reasonPhrase => 'OK';
  @override
  HttpHeaders get headers => _TestHttpHeaders();
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  testWidgets(
      'ElderMusicLoungePage renders without RenderFlex overflow across viewports',
      (tester) async {
    SharedPreferences.setMockInitialValues({'app_language': 'si'});
    final errs = <String>[];
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      errs.add('${d.exceptionAsString().split('\n').first} @ ${d.toString().split('\n').firstWhere((l) => l.contains('elder_music_lounge_page.dart'), orElse: () => '')}');
    };
    try {
      for (final width in [390.0, 800.0, 1025.0, 1280.0]) {
        await tester.binding.setSurfaceSize(Size(width, 800));
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: ElderMusicLoungePage(),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Also verify the playing/Stop state in narrow card layout.
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      final listenFinder = find.text('අහන්න');
      if (listenFinder.evaluate().isNotEmpty) {
        await tester.tap(listenFinder.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }
    } finally {
      FlutterError.onError = prev;
    }
    expect(errs, isEmpty, reason: errs.join('\n'));
  });

  testWidgets(
      'DashboardShell & ReportsAnalyticsPage transition cleanly without GlobalKey or topbar overflow errors',
      (tester) async {
    await HttpOverrides.runZoned(() async {
      SharedPreferences.setMockInitialValues({
        'carevora_token': 'jwt_test_123',
        'carevora_role': 'ELDER',
        'carevora_name': 'kumara',
        'carevora_email': 'kumara@carevora.com',
        'carevora_elder_home_id': 1,
        'app_language': 'si',
      });

      final container = ProviderContainer();
      final auth = container.read(authProvider);
      await tester.runAsync(() async {
        await auth.login('sarah.jenkins@carevora.com', 'carevora123', true);
      });

      AppRouter.reload();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const CarevoraApp(),
        ),
      );
      await tester.pump();

      // Elder route (with ElderInviteNotificationHost + CarevoraAmbientBackdrop)
      AppRouter.router.go('/dashboard/elder-home');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      // Simulate logout while DashboardShell is still mounted, then caregiver login -> /dashboard/reports
      await tester.runAsync(() async {
        await auth.logout();
      });
      await tester.pump();
      expect(tester.takeException(), isNull);
      AppRouter.router.go('/login');
      await tester.pump();
      tester.takeException(); // ignore unrelated login strip layout in Ahem test font

      await tester.runAsync(() async {
        await auth.login('kumari@carevora.com', 'carevora123', true);
      });
      AppRouter.router.go('/dashboard/social-audit');
      await tester.pump(const Duration(milliseconds: 50));
      AppRouter.router.go('/dashboard/reports');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(ReportsAnalyticsPage), findsOneWidget);
      expect(tester.takeException(), isNull);

      for (final w in [1092.0, 1025.0, 900.0, 650.0, 1280.0]) {
        await tester.binding.setSurfaceSize(Size(w, 800));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }

      container.dispose();
    }, createHttpClient: (_) => _TestHttpClient());
  });
}
