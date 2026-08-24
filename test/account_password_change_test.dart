import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiv_project_app/core/api_client.dart';
import 'package:hiv_project_app/features/patient/account/account_screen.dart';
import 'package:hiv_project_app/shared/i18n.dart';

// Regression coverage for the account password-change flow — this exact feature root-caused
// a real production credential-reset incident (autofill silently repopulating the password
// field, sent as-is on save; see HIV-Project-App/CLAUDE.md's 2026-07-31 "Security" entry).
// Drives the real AccountScreen through Flutter's test framework, same pattern as
// screening_questions_edit_test.dart: a fake HttpClientAdapter stands in for the backend.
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
    if (options.path == '/account' && options.method == 'PATCH') {
      return _json({'ok': true, 'user': options.data, 'token': _fakeJwt()});
    }
    throw StateError('Unhandled request: ${options.method} ${options.path}');
  }

  ResponseBody _json(Map<String, dynamic> body) {
    final bytes = utf8.encode(jsonEncode(body));
    return ResponseBody.fromBytes(bytes, 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }
}

// A JwtDecoder-parseable fake token (standard base64, not base64url — JwtDecoder's decode()
// uses base64.normalize, which only handles the standard alphabet) — good enough to satisfy
// AuthController.updateProfile()'s AuthUser.fromToken(token) call, not a real signed JWT.
String _fakeJwt() {
  final payload = base64.encode(utf8.encode(jsonEncode({
    'userId': 1,
    'email': 'admin@medicare-hiv.dev',
    'name': 'Admin',
    'role': 'ADMIN',
    'exp': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
  })));
  return 'header.$payload.signature';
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

  Future<_FakeAdapter> pumpAccountScreen(WidgetTester tester) async {
    final fake = _FakeAdapter();
    final originalAdapter = dio.httpClientAdapter;
    dio.httpClientAdapter = fake;
    addTearDown(() => dio.httpClientAdapter = originalAdapter);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: AccountScreen())),
    );
    await _settle(tester);

    await tester.enterText(find.widgetWithText(TextFormField, AppStrings.t('name')), 'Admin');
    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('email')), 'admin@medicare-hiv.dev');
    await tester.tap(find.text(AppStrings.t('changePassword')));
    await _settle(tester);

    return fake;
  }

  // The Save button sits past the password fields, below the fold in the test surface's
  // default 600px viewport — Flutter's finders treat scrolled-out ListView children as
  // offstage by default, so a real tap() can't reach it. Same workaround already established
  // in screening_questions_edit_test.dart: invoke onPressed directly, exercising the same
  // _save() validation/submit logic a real tap would.
  Future<void> saveAccountForm(WidgetTester tester) async {
    final saveButton = tester.widget<FilledButton>(find.byType(FilledButton, skipOffstage: false));
    saveButton.onPressed?.call();
    await _settle(tester);
  }

  testWidgets('empty current password blocks submit', (tester) async {
    final fake = await pumpAccountScreen(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('newPassword')), 'newpassword123');
    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('confirmNewPassword')), 'newpassword123');
    await saveAccountForm(tester);

    expect(find.text(AppStrings.t('currentPasswordRequired')), findsOneWidget);
    expect(fake.requests.where((r) => r.method == 'PATCH').isEmpty, isTrue);
  });

  testWidgets('too-short new password blocks submit', (tester) async {
    final fake = await pumpAccountScreen(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('currentPassword')), 'currentpass');
    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('newPassword')), 'short');
    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('confirmNewPassword')), 'short');
    await saveAccountForm(tester);

    expect(find.text(AppStrings.t('passwordMinLength')), findsOneWidget);
    expect(fake.requests.where((r) => r.method == 'PATCH').isEmpty, isTrue);
  });

  testWidgets('mismatched confirm password blocks submit', (tester) async {
    final fake = await pumpAccountScreen(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('currentPassword')), 'currentpass');
    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('newPassword')), 'newpassword123');
    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('confirmNewPassword')), 'doesnotmatch');
    await saveAccountForm(tester);

    expect(find.text(AppStrings.t('newPasswordsDoNotMatch')), findsOneWidget);
    expect(fake.requests.where((r) => r.method == 'PATCH').isEmpty, isTrue);
  });

  testWidgets('valid password change submits old+new password to the API', (tester) async {
    final fake = await pumpAccountScreen(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('currentPassword')), 'currentpass');
    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('newPassword')), 'newpassword123');
    await tester.enterText(
      find.widgetWithText(TextFormField, AppStrings.t('confirmNewPassword')), 'newpassword123');
    await saveAccountForm(tester);

    final patchRequests = fake.requests.where((r) => r.method == 'PATCH' && r.path == '/account');
    expect(patchRequests, hasLength(1));
    final body = patchRequests.first.data as Map;
    expect(body['oldPassword'], 'currentpass');
    expect(body['password'], 'newpassword123');
    expect(find.text(AppStrings.t('saved'), skipOffstage: false), findsOneWidget);
  });
}
