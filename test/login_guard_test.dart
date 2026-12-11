import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:se_mobile/requests/login_request.dart';
import 'package:se_mobile/screens/admin_security_tab.dart';
import 'package:se_mobile/utils/lang.dart';
import 'package:se_mobile/utils/localization.dart';

import 'support/fake_server.dart';

/// Защита входа: что видит человек, которого не пустили, и что видит
/// администратор во вкладке «Безопасность».
void main() {
  Future<void> pumpFor(WidgetTester tester, int times) async {
    for (var i = 0; i < times; i++) {
      await tester
          .runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
  }

  Future<void> tryLogin(WidgetTester tester, int status, Object body) async {
    await tester.runAsync(Lang.initDates);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final server = FakeServer(status, jsonEncode(body),
        contentType: 'application/json; charset=utf-8');
    await HttpOverrides.runWithHttpOverrides(() async {
      await tester.pumpWidget(GetMaterialApp(
        translations: LocaleString(),
        locale: const Locale('ru'),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => loginToAccount('450', 'не-тот', context),
            child: const Text('войти'),
          ),
        ),
      ));
      await tester.tap(find.text('войти'));
      await pumpFor(tester, 5);
    }, server);
  }

  testWidgets('учётка закрыта насовсем — сказано, к кому идти',
      (tester) async {
    await tryLogin(
        tester, 429, {'message': 'Failure', 'error': 'blocked'});
    expect(find.text('Вход заблокирован'), findsOneWidget);
    expect(find.textContaining('обратитесь в ОИТиС'), findsOneWidget);
  });

  testWidgets('закрыт адрес — сказано, сколько ждать', (tester) async {
    await tryLogin(tester, 429,
        {'message': 'Failure', 'error': 'ip_blocked', 'retry_after': 1800});
    expect(find.textContaining('С вашего адреса'), findsOneWidget);
    expect(find.textContaining('через 30 мин.'), findsOneWidget);
  });

  testWidgets('код просрочен — не «неверный пароль»', (tester) async {
    await tryLogin(
        tester, 200, {'message': 'Failure', 'error': 'code_expired'});
    expect(find.text('Срок кода истёк'), findsOneWidget);
    expect(find.text('Неверный логин или пароль'), findsNothing);
  });

  testWidgets('вкладка «Безопасность»: подбор, закрытое и открыть',
      (tester) async {
    await tester.runAsync(Lang.initDates);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'token': 't'});
    final paths = <String>[];
    final report = {
      'message': 'Success',
      'hours': 24,
      'rules': {
        'lock_after': 5, 'block_after': 10, 'ip_limit': 20,
        'ip_block_minutes': 60, 'code_days': 7,
      },
      'stats': {
        'ok': 41, 'people': 30, 'failed': 57, 'failed_accounts': 22,
        'failed_ips': 2, 'codes_active': 12, 'codes_expired': 3,
      },
      'attack': {'active': true, 'failures': 50, 'accounts': 20, 'ips': 1},
      'blocked_accounts': [
        {'login': '450', 'name': 'Подборов Тест',
         'blocked_at': '2026-12-11T05:00:00+00:00', 'failed_attempts': 10},
      ],
      'locked_accounts': [],
      'blocked_ips': [
        {'ip': '203.0.113.9', 'blocked_until': '2026-12-11T06:00:00+00:00',
         'failures': 20, 'refused': 140},
      ],
      'top_ips': [
        {'ip': '203.0.113.9', 'failures': 55, 'accounts': 21,
         'last_at': '2026-12-11T05:10:00+00:00', 'blocked': true,
         'trusted': false},
      ],
      'events': [
        {'id': 2, 'at': '2026-12-11T05:10:00+00:00', 'login': 'nobody',
         'name': '', 'ip': '203.0.113.9', 'result': 'unknown',
         'channel': 'login', 'agent': 'python-requests/2.32'},
        {'id': 1, 'at': '2026-12-11T05:09:00+00:00', 'login': '451',
         'name': 'Входов Тест', 'ip': '198.51.100.4', 'result': 'ok',
         'channel': 'qr', 'agent': 'SE-mobile 2.3.0 · Dart/3.9'},
      ],
    };
    final server = FakeServer.routed((method, url, body) {
      paths.add('$method ${url.path}');
      if (url.path == '/api/admin/security') {
        return (200, jsonEncode(report));
      }
      return (200, jsonEncode({'message': 'Success'}));
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      await tester.pumpWidget(GetMaterialApp(
        translations: LocaleString(),
        locale: const Locale('ru'),
        home: const Scaffold(body: AdminSecurityTab()),
      ));
      await pumpFor(tester, 5);
      expect(find.text('Похоже на подбор паролей'), findsOneWidget);
      expect(find.text('Подборов Тест'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Разблокировать'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Разблокировать'));
      await pumpFor(tester, 5);

      // Журнал — ниже: скрипт виден по тому, чем входили.
      await tester.scrollUntilVisible(
          find.textContaining('python-requests'), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('нет такого логина'), findsOneWidget);
    }, server);
    expect(paths, contains('POST /api/admin/security/accounts/450/unblock'));
    // Снэкбар GetX живёт на таймерах: дать им отработать.
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
