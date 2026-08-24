import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hiv_project_app/main.dart';
import 'package:hiv_project_app/shared/i18n.dart';

// Real-device smoke test — the app's first device-level E2E, closing a Full-Testing.md
// gap (no integration_test coverage existed at all). Deliberately stops short of a real
// network login: this app has no local-only test backend to point at (the default API
// base URL is the live production deployment, and this suite shouldn't create real
// sessions/rows there), so it drives the actual OS-level tap/type/navigate path — landing
// -> Login -> empty-field validation on a real device/OS text input stack, which a plain
// `flutter test` widget test can't fully exercise (no real platform text input, no real
// hit-testing/gesture arena). Add a real network-backed flow here once a disposable test
// backend exists to point --dart-define=API_BASE_URL at.
// `AmbientGlow` (used behind the landing/login background) runs an infinite
// `.repeat(reverse: true)` animation — `pumpAndSettle()` waits for zero pending frames,
// which an infinite-repeat animation never reaches, so it hits its own internal timeout
// on real devices (confirmed: build/install succeeded, then `pumpAndSettle timed out` on
// the very first pump). Bounded pumping instead — settles finite transitions (page
// slide/fade, dialog open) without ever waiting on the ambient loop.
Future<void> settle(WidgetTester tester, {int times = 10, Duration step = const Duration(milliseconds: 100)}) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(step);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('landing -> login -> empty-field validation, on a real device', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MediCareHivApp()));
    await settle(tester);

    expect(find.text(AppStrings.t('landingSignIn')), findsOneWidget);
    await tester.tap(find.text(AppStrings.t('landingSignIn')));
    await settle(tester);

    // Real device tap goes straight to Log In (no fake adapter here — this is the actual
    // app talking to whatever API_BASE_URL is), submit with both fields empty.
    await tester.tap(find.text(AppStrings.t('login')));
    await settle(tester);

    expect(find.text(AppStrings.t('email')), findsNWidgets(2)); // label + validator message
    expect(find.text(AppStrings.t('password')), findsNWidgets(2));
  });
}
