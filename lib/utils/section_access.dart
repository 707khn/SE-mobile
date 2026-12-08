import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'variables.dart';

/// Разделы, которые пока видят только ОИТиС и ОБиНУ: «Отпуск», «Задачи»,
/// «Командировки», «Медосмотры», «Техника и отключения».
///
/// Остальным они скрыты из меню, с главной и с нижней панели, пока разделы
/// обкатывают свои. Решаем по подразделению из /api/me (поле `department`):
/// должности в этих отделах разные, а подразделение одно. Ответ помним между
/// запусками — без связи меню не должно меняться.
///
/// Открыть разделы всем — вернуть true из [isPilotDepartment].
bool isPilotDepartment(String department) {
  final d = department.toLowerCase().replaceAll('ё', 'е');
  return d.contains('оитис') ||
      d.contains('информационных технологий') ||
      d.contains('обину') ||
      d.contains('бухгалтерского и налогового');
}

class SectionAccess {
  SectionAccess._();

  /// null — подразделение ещё не знаем (первый вход, сервер не ответил).
  /// Пока не знаем — разделы скрыты.
  static final ValueNotifier<bool?> pilot = ValueNotifier<bool?>(null);
  static const _key = 'pilot_sections';

  /// Видны ли разделы. Администратор системы видит всё.
  static bool allowed(String job) =>
      pilot.value == true || job.toLowerCase().contains('администратор системы');

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      pilot.value = prefs.getBool(_key);
    } catch (_) {
      pilot.value = null;
    }
  }

  static Future<void> saveDepartment(String? department) async {
    if (department == null) return;
    final value = isPilotDepartment(department);
    pilot.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, value);
    } catch (_) {}
  }

  /// Спрашивает подразделение у сервера, если оно ещё не известно: сразу
  /// после входа паролем, по QR-коду или из Safari ответ входа его не несёт.
  static Future<void> ensureKnown() async {
    if (pilot.value != null) return;
    try {
      final r = await http
          .get(Uri.parse('${AppValues.baseUrl}/api/me'),
              headers: await authHeaders())
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return;
      final b = jsonDecode(r.body);
      if (b is Map && b['message'] == 'Success') {
        await saveDepartment(b['department'] as String?);
      }
    } catch (_) {}
  }
}
