import 'dart:convert';

import 'package:audy_app/src/core/app_routes.dart';
import 'package:audy_app/src/features/auth/web_admin_access_page.dart';
import 'package:audy_app/src/services/auth_service.dart';
import 'package:audy_app/src/services/web_admin_service.dart';
import 'package:audy_app/src/state/audy_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/audy_test_environment.dart';

class _DemoAuth extends AuthService {
  @override
  Future<UserProfile> adoptWebDemoSession(
    String refreshToken, {
    required AppMode expectedMode,
  }) async {
    expect(refreshToken, 'test-refresh');
    return UserProfile(
      id: 'demo',
      name: 'Demo account',
      age: 10,
      role: expectedMode == AppMode.child ? 'child' : 'caretaker',
      createdAt: DateTime(2026),
    );
  }
}

class _DemoController extends AudyController {
  UserProfile? selectedProfile;

  @override
  Future<void> setUser(UserProfile profile) async => selectedProfile = profile;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeAudyTestEnvironment);

  for (final (label, mode, profileMode) in [
    ('Student', 'student', AppMode.child),
    ('Caretaker', 'caretaker', AppMode.caretaker),
  ]) {
    testWidgets('Admin unlock can sign in as $label', (tester) async {
      final controller = _DemoController();
      addTearDown(controller.dispose);
      final service = WebAdminService(
        baseUrl: 'https://backend.example.test',
        client: MockClient((request) async {
          final data = jsonDecode(request.body);
          if (request.url.path == '/api/web-admin/unlock') {
            return data['password'] == 'test-gate'
                ? http.Response('{"grant":"short-lived-grant"}', 200)
                : http.Response('{}', 401);
          }
          expect(request.url.path, '/api/web-admin/sign-in');
          expect(data, {'grant': 'short-lived-grant', 'mode': mode});
          return http.Response('{"refresh_token":"test-refresh"}', 200);
        }),
      );
      await tester.pumpWidget(
        AudyScope(
          controller: controller,
          child: MaterialApp(
            initialRoute: '/test-admin',
            routes: {
              AppRoutes.dashboard: (_) =>
                  const Scaffold(body: Text('Demo dashboard')),
              '/test-admin': (_) => WebAdminAccessPage(
                authService: _DemoAuth(),
                adminService: service,
              ),
            },
          ),
        ),
      );

      expect(find.text(label), findsNothing);
      await tester.enterText(find.byType(TextField), 'wrong');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
        find.text('That password didn’t match. Try again.'),
        findsOneWidget,
      );
      expect(find.text(label), findsNothing);

      await tester.enterText(find.byType(TextField), 'test-gate');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Student'), findsOneWidget);
      expect(find.text('Caretaker'), findsOneWidget);

      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(controller.selectedProfile?.mode, profileMode);
      expect(find.text('Demo dashboard'), findsOneWidget);
    });
  }
}
