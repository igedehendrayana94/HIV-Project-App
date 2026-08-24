import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiv_project_app/core/api_client.dart';
import 'package:hiv_project_app/features/provider/consultations/consultation_thread_screen.dart';
import 'package:hiv_project_app/features/provider/consultations/consultations_inbox_screen.dart';
import 'package:hiv_project_app/shared/i18n.dart';

// Coverage for the consultations Claim/Reject actions — business-logic risk flagged by the
// Full-Testing audit (server-side these are atomic, race-guarded endpoints; this confirms the
// client renders correctly and calls the right endpoint for each action).
class _FakeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final Map<String, dynamic> Function(RequestOptions) responder;

  _FakeAdapter(this.responder);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = responder(options);
    return _json(body);
  }

  ResponseBody _json(Map<String, dynamic> body) {
    final bytes = utf8.encode(jsonEncode(body));
    return ResponseBody.fromBytes(bytes, 200, headers: {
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

  testWidgets('reject on an unclaimed row shows confirm, then calls the reject endpoint', (tester) async {
    var rejectCalled = false;
    final fake = _FakeAdapter((options) {
      if (options.path == '/consultations' && options.method == 'GET') {
        return {
          'consultations': [
            if (!rejectCalled)
              {
                'id': 1,
                'status': 'OPEN',
                'urgency': 'ROUTINE',
                'createdAt': DateTime.now().toIso8601String(),
                'patientName': 'Test Patient',
                'assignedProviderName': null,
              }
          ],
        };
      }
      if (options.path == '/consultations/1/reject' && options.method == 'POST') {
        rejectCalled = true;
        return {'ok': true};
      }
      throw StateError('Unhandled request: ${options.method} ${options.path}');
    });
    final originalAdapter = dio.httpClientAdapter;
    dio.httpClientAdapter = fake;
    addTearDown(() => dio.httpClientAdapter = originalAdapter);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ConsultationsInboxScreen())),
    );
    await _settle(tester);

    expect(find.text('Test Patient'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget); // canReject renders the reject icon

    await tester.tap(find.byIcon(Icons.close));
    await _settle(tester);

    // Confirm dialog is up, real endpoint not called yet.
    expect(find.text(AppStrings.t('areYouSure')), findsOneWidget);
    expect(rejectCalled, isFalse);

    await tester.tap(find.text(AppStrings.t('reject')).last);
    await _settle(tester);

    expect(rejectCalled, isTrue);
    expect(fake.requests.any((r) => r.method == 'POST' && r.path == '/consultations/1/reject'), isTrue);
    // List re-fetched after the reject (ref.invalidate), row is gone from the (now-empty) queue.
    expect(find.text('Test Patient'), findsNothing);

    // Cancel the timer's still-pending 8s tick before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('claim button on an OPEN thread calls the claim endpoint', (tester) async {
    var claimed = false;
    final fake = _FakeAdapter((options) {
      if (options.path == '/consultations/1/messages' && options.method == 'GET') {
        return {
          'messages': [],
          'status': claimed ? 'IN_REVIEW' : 'OPEN',
          'patientId': 5,
          'patientName': 'Test Patient',
        };
      }
      if (options.path == '/consultations/1/claim' && options.method == 'POST') {
        claimed = true;
        return {'ok': true};
      }
      throw StateError('Unhandled request: ${options.method} ${options.path}');
    });
    final originalAdapter = dio.httpClientAdapter;
    dio.httpClientAdapter = fake;
    addTearDown(() => dio.httpClientAdapter = originalAdapter);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: ConsultationThreadScreen(consultationId: 1)),
      ),
    );
    await _settle(tester);

    expect(find.text(AppStrings.t('claim')), findsOneWidget);
    expect(claimed, isFalse);

    await tester.tap(find.text(AppStrings.t('claim')));
    await _settle(tester);

    expect(claimed, isTrue);
    expect(fake.requests.any((r) => r.method == 'POST' && r.path == '/consultations/1/claim'), isTrue);
    // Status flipped to IN_REVIEW after the reload, Claim replaced by Mark Resolved.
    expect(find.text(AppStrings.t('claim')), findsNothing);
    expect(find.text(AppStrings.t('markResolved')), findsOneWidget);

    // Cancel the thread screen's own 10s polling timer before the test ends.
    await tester.pumpWidget(const SizedBox());
  });
}
