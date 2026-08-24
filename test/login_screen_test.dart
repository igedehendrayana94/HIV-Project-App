import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiv_project_app/core/api_client.dart';
import 'package:hiv_project_app/features/auth/login_screen.dart';
import 'package:hiv_project_app/shared/i18n.dart';

// Widget coverage for the login form — empty-field validation, and a failed login surfacing
// the backend's real error message rather than a blind generic fallback. Same fake-adapter
// pattern as screening_questions_edit_test.dart / account_password_change_test.dart.
class _FakeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.path == '/auth/login' && options.method == 'POST') {
      return _json(401, {'error': 'Invalid email or password'});
    }
    throw StateError('Unhandled request: ${options.method} ${options.path}');
  }

  ResponseBody _json(int statusCode, Map<String, dynamic> body) {
    final bytes = utf8.encode(jsonEncode(body));
    return ResponseBody.fromBytes(bytes, statusCode, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  const secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  testWidgets('empty email/password blocks submit, no request sent', (tester) async {
    final fake = _FakeAdapter();
    final originalAdapter = dio.httpClientAdapter;
    dio.httpClientAdapter = fake;
    addTearDown(() => dio.httpClientAdapter = originalAdapter);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LoginScreen())),
    );
    await _settle(tester);

    await tester.tap(find.text(AppStrings.t('login')));
    await _settle(tester);

    expect(find.text(AppStrings.t('email')), findsNWidgets(2)); // label + validator message
    expect(find.text(AppStrings.t('password')), findsNWidgets(2));
    expect(fake.requests, isEmpty);
  });

  testWidgets('failed login surfaces the real backend error message', (tester) async {
    final fake = _FakeAdapter();
    final originalAdapter = dio.httpClientAdapter;
    dio.httpClientAdapter = fake;
    addTearDown(() => dio.httpClientAdapter = originalAdapter);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LoginScreen())),
    );
    await _settle(tester);

    await tester.enterText(find.widgetWithText(TextFormField, AppStrings.t('email')), 'wrong@example.com');
    await tester.enterText(find.widgetWithText(TextFormField, AppStrings.t('password')), 'wrongpassword');
    await tester.tap(find.text(AppStrings.t('login')));
    await _settle(tester);

    expect(fake.requests.where((r) => r.method == 'POST' && r.path == '/auth/login'), hasLength(1));
    expect(find.text('Invalid email or password'), findsOneWidget);
  });
}
