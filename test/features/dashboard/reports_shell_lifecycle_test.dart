import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:carevora/core/localization/app_language.dart';
import 'package:carevora/core/router/app_router.dart';
import 'package:carevora/features/assessment/presentation/assessment_session_page.dart';
import 'package:carevora/features/assessment/presentation/caregiver_social_audit_dashboard_page.dart';
import 'package:carevora/features/assessment/presentation/emotional_wellness_page.dart';
import 'package:carevora/features/auth/application/auth_controller.dart';
import 'package:carevora/features/dashboard/presentation/reports_analytics_page.dart';
import 'package:carevora/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LifecycleHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _LifecycleHttpRequest(url, 'GET');

  @override
  Future<HttpClientRequest> postUrl(Uri url) async =>
      _LifecycleHttpRequest(url, 'POST');

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _LifecycleHttpRequest(url, method);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LifecycleHttpRequest implements HttpClientRequest {
  final Uri url;
  final String _httpMethod;
  final List<int> _bodyBytes = [];
  _LifecycleHttpRequest(this.url, this._httpMethod);
  @override
  String get method => _httpMethod;
  @override
  final HttpHeaders headers = _LifecycleHttpHeaders();
  @override
  int contentLength = -1;
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  bool bufferOutput = true;
  @override
  Encoding encoding = utf8;
  @override
  void add(List<int> data) => _bodyBytes.addAll(data);
  @override
  void write(Object? obj) => _bodyBytes.addAll(utf8.encode(obj.toString()));
  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      _bodyBytes.addAll(chunk);
    }
  }

  @override
  Future<HttpClientResponse> close() async {
    final path = url.path;
    final nowIso = DateTime.now().toIso8601String();
    String body = jsonEncode({'success': true, 'data': []});

    if (path.endsWith('/api/auth/login')) {
      body = jsonEncode({
        'success': true,
        'token': 'cg-tok',
        'role': 'CAREGIVER',
        'userName': 'kumari',
        'elderHomeName': 'Serene Valley Senior Living',
        'elderHomeId': 1,
      });
    } else if (path.endsWith('/api/residents')) {
      body = jsonEncode({
        'success': true,
        'data': [
          {
            'id': 5,
            'name': 'san',
            'age': 75,
            'roomNumber': '101',
            'elderHomeName': 'Serene Valley Senior Living',
            'elderHomeId': 1,
            'riskLevel': 'MODERATE',
          },
        ],
      });
    } else if (path.endsWith('/api/social-audits/dashboard')) {
      body = jsonEncode({
        'success': true,
        'data': [
          {
            'residentId': 5,
            'residentName': 'san',
            'roomNumber': '101',
            'age': 75,
            'hasCompletedAudit': false,
            'totalAuditsCount': 0,
            'scheduleText': 'Weekly Music Therapy',
          },
        ],
      });
    } else if (path.contains('/api/cognitive/assessments/resident/')) {
      body = jsonEncode({
        'success': true,
        'data': [
          {'id': 11, 'acrfScore': 82.0, 'createdAt': nowIso},
        ],
      });
    } else if (path.contains('/api/assessments/resident/')) {
      body = jsonEncode({
        'success': true,
        'data': [
          {'id': 21, 'overallScore': 76.0, 'timestamp': nowIso},
        ],
      });
    } else if (path.contains('/api/metabolic/resident/')) {
      body = jsonEncode({
        'success': true,
        'data': {
          'content': [
            {
              'id': 31,
              'createdAt': nowIso,
              'outcomes': [
                {'key': 'diabetes', 'status': 'ok', 'probability': 0.15, 'riskTier': 'low'},
              ],
            },
          ],
        },
      });
    }
    return _LifecycleHttpResponse(utf8.encode(body));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LifecycleHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void removeAll(String name) {}
  @override
  void forEach(void Function(String name, List<String> values) action) {}
  @override
  List<String>? operator [](String name) => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LifecycleHttpResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final List<int> _bytes;
  _LifecycleHttpResponse(this._bytes);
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
  HttpHeaders get headers => _LifecycleHttpHeaders();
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
      'DashboardShell keeps ShellRoute Navigator stable across breakpoints, reassemble, and login->reports',
      (tester) async {
    final lifecycleErrors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.exceptionAsString();
      if (!msg.contains('RenderFlex overflowed')) {
        lifecycleErrors.add(details);
      }
    };

    try {
      SharedPreferences.setMockInitialValues({
        'carevora_app_language': 'si',
        'carevora_token': 'cg-tok',
        'carevora_role': 'CAREGIVER',
        'carevora_user_name': 'kumari',
        'carevora_elder_home_name': 'Serene Valley Senior Living',
        'carevora_elder_home_id': 1,
      });

      await HttpOverrides.runZoned(() async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        AppRouter.reload();
        await tester.pumpWidget(const ProviderScope(child: CarevoraApp()));
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Navigate to /dashboard/reports and verify it renders
        AppRouter.router.go('/dashboard/reports');
        for (int i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(find.byType(ReportsAnalyticsPage), findsOneWidget);

        // 2. Resize across desktop -> tablet -> mobile -> desktop
        tester.view.physicalSize = const Size(820, 720);
        await tester.pump(const Duration(milliseconds: 100));
        tester.view.physicalSize = const Size(480, 720);
        await tester.pump(const Duration(milliseconds: 100));
        tester.view.physicalSize = const Size(1280, 720);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(ReportsAnalyticsPage), findsOneWidget);

        // 3. Reassemble & switch language
        final container = ProviderScope.containerOf(
          tester.element(find.byType(CarevoraApp)),
        );
        container.read(languageProvider).toggleLanguage();
        await tester.pump(const Duration(milliseconds: 100));
        final reassembleFuture = tester.binding.reassembleApplication();
        await tester.pump();
        await reassembleFuture;

        // 4. Switch to Social Audit and back, then logout -> login -> /dashboard/reports
        AppRouter.router.go('/dashboard/social-audit');
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(CaregiverSocialAuditDashboardPage), findsOneWidget);

        final logoutFuture = container.read(authProvider).logout();
        await tester.pump(const Duration(milliseconds: 50));
        await logoutFuture;
        AppRouter.router.go('/login');
        await tester.pump(const Duration(milliseconds: 300));

        final loginFuture = container
            .read(authProvider)
            .login('kumari@carevora.com', 'pass123', false);
        await tester.pump(const Duration(milliseconds: 50));
        await loginFuture;
        AppRouter.router.go('/dashboard/reports');
        for (int i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(find.byType(ReportsAnalyticsPage), findsOneWidget);

        await tester.pump(const Duration(seconds: 4));
      }, createHttpClient: (_) => _LifecycleHttpClient());

      expect(lifecycleErrors, isEmpty);
    } finally {
      FlutterError.onError = prevOnError;
    }
  });

  testWidgets(
      'Caregiver navigation across emotional, cognitive, social-audit, residents, metabolic has zero dispose or constraint errors',
      (tester) async {
    final lifecycleErrors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.exceptionAsString();
      if (!msg.contains('RenderFlex overflowed')) {
        lifecycleErrors.add(details);
      }
    };

    try {
      SharedPreferences.setMockInitialValues({
        'carevora_app_language': 'si',
        'carevora_token': 'cg-tok',
        'carevora_role': 'CAREGIVER',
        'carevora_user_name': 'kumari',
        'carevora_elder_home_name': 'Serene Valley Senior Living',
        'carevora_elder_home_id': 1,
        'eye_comfort_warm_tint': true,
      });

      await HttpOverrides.runZoned(() async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        AppRouter.reload();
        await tester.pumpWidget(const ProviderScope(child: CarevoraApp()));
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Enter /dashboard/emotional and navigate away quickly before async voice init completes
        AppRouter.router.go('/dashboard/emotional');
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(EmotionalWellnessPage), findsOneWidget);

        AppRouter.router.go('/dashboard/cognitive/session');
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(AssessmentSessionPage), findsOneWidget);

        // 2. Cycle remaining caregiver routes
        for (final route in const [
          '/dashboard/social-audit',
          '/dashboard/residents',
          '/dashboard/metabolic',
          '/dashboard/reports',
          '/dashboard/cognitive/session',
        ]) {
          AppRouter.router.go(route);
          await tester.pump(const Duration(milliseconds: 150));
        }

        // 3. Stress LayoutBuilder widths (including micro < 14px content width)
        for (final size in const [
          Size(1280, 720),
          Size(1020, 720),
          Size(590, 720),
          Size(48, 720),
          Size(1280, 720),
        ]) {
          tester.view.physicalSize = size;
          await tester.pump(const Duration(milliseconds: 50));
        }

        // 4. Switch across emotional <-> cognitive again and reassemble
        AppRouter.router.go('/dashboard/emotional');
        await tester.pump(const Duration(milliseconds: 20));
        AppRouter.router.go('/dashboard/cognitive/session');
        await tester.pump(const Duration(milliseconds: 200));

        final reassembleFuture = tester.binding.reassembleApplication();
        await tester.pump();
        await reassembleFuture;

        await tester.pump(const Duration(seconds: 4));
      }, createHttpClient: (_) => _LifecycleHttpClient());

      expect(lifecycleErrors, isEmpty);
    } finally {
      FlutterError.onError = prevOnError;
    }
  });
}
