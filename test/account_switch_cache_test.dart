import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiv_project_app/core/api_client.dart';
import 'package:hiv_project_app/core/auth_state.dart';
import 'package:hiv_project_app/features/patient/history/history_provider.dart';

class _Auth extends AuthController {
  @override
  Future<AuthUser?> build() async => _user(1);
  void become(int id) => state = AsyncData(_user(id));
}

AuthUser _user(int id) => AuthUser(userId: id, email: '$id@contoh.test', name: '$id', role: 'PATIENT');

class _Adapter implements HttpClientAdapter {
  int calls = 0;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    calls++;
    return ResponseBody.fromString(jsonEncode({'screeningAssessments': []}), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('screening history is refetched when a different account signs in', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (call) async => null);
    final adapter = _Adapter();
    dio.httpClientAdapter = adapter;
    final c = ProviderContainer(overrides: [authProvider.overrideWith(_Auth.new)]);
    addTearDown(c.dispose);
    await c.read(authProvider.future);
    await c.read(screeningHistoryProvider.future);
    expect(adapter.calls, 1);

    (c.read(authProvider.notifier) as _Auth).become(2);
    await c.read(screeningHistoryProvider.future);
    expect(adapter.calls, 2);
  });
}
