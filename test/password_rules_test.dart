import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:se_mobile/screens/change_password_screen.dart';
import 'package:se_mobile/utils/lang.dart';
import 'package:se_mobile/utils/localization.dart';
import 'package:se_mobile/utils/password_rules.dart';

import 'support/fake_server.dart';

/// Слишком простой пароль: «Слишком простой пароль» — сразу, пока набирают.
///
/// Те же образцы — в se-mobile-backend/tests/test_password_rules.py: сервер
/// и приложение должны отвечать одинаково.
void main() {
  const weak = [
    '12345678', 'qwerty123', 'Qwerty2024!', 'password1', 'P@ssw0rd!',
    'gfhjkm123', '01011990', '12.05.1987', '19870512', '87771234567',
    '7771234567', '12341234', 'qweqweqwe', 'asdfghjk', '1qaz2wsx',
    'zaq12wsx', 'йцукенгш', 'Пароль2024', 'admin2024', 'semey2025',
    '11112222', 'abcabcab', 'qwertyuiop', 'Kazakhstan1', 'zxcvbnm,',
    r'!@#$%^&*', 'Abc-1234',
  ];
  const strong = [
    'корова-зелёный-чай', 'Tr0ub4dor&3x', 'bluehorse77', '45019876',
    'Lena1985Astana', 'mysecretcat', 'qwrtz9182', 'Semey-Engineering-7',
    'Hj7#kLm2', 'Kot-4891', 'Цех-2026-ok', 'новая-длинная-фраза-2026',
  ];

  test('простые узнаёт', () {
    for (final p in weak) {
      expect(isTooSimplePassword(p), isTrue, reason: p);
    }
  });

  test('нормальные пропускает', () {
    for (final p in strong) {
      expect(isTooSimplePassword(p), isFalse, reason: p);
    }
  });

  testWidgets('надпись появляется сразу, и к серверу не ходим',
      (tester) async {
    await tester.runAsync(Lang.initDates);
    FlutterSecureStorage.setMockInitialValues({'token': 't'});
    final server = FakeServer.routed(
        (method, url, body) => (200, jsonEncode({'message': 'Success'})));
    await HttpOverrides.runWithHttpOverrides(() async {
      await tester.pumpWidget(GetMaterialApp(
        translations: LocaleString(),
        locale: const Locale('ru'),
        home: const ChangePasswordScreen(
            fullName: 'Простов Тест', job: 'Слесарь', currentPassword: '48213'),
      ));
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'qwerty123');
      await tester.pump();
      expect(find.textContaining('Слишком простой пароль'), findsOneWidget);
      await tester.enterText(fields.at(1), 'qwerty123');
      await tester.tap(find.byType(ElevatedButton));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
      }
    }, server);
    expect(server.requests, isEmpty);
    expect(find.textContaining('Слишком простой пароль'), findsWidgets);
  });
}
