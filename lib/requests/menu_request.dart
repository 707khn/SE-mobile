import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/variables.dart';
import '../utils/api.dart';
import '../utils/load_problem.dart';
import '../utils/offline_cache.dart';

/// Replaces the whole menu for [date]. The backend wipes that day's items and
/// re-inserts what is sent, so pass the complete list, not just the changes.
Future<bool> saveMenuForDate(String date, List<Map<String, dynamic>> items) async {
  try {
    final response = await http
        .post(
          Uri.parse('${AppValues.baseUrl}/api/menu'),
          headers: await authHeaders(),
          body: jsonEncode({'date': date, 'items': items}),
        )
        .timeout(const Duration(seconds: 15));
    if (await handledUnauthorized(response)) return false;
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['message'] == 'Success';
    }
    return false;
  } on TimeoutException {
    return false;
  } catch (_) {
    return false;
  }
}

/// Меню за [date].
///
/// Не загрузилось — отдаёт меню, сохранённое в прошлый раз, если [offline].
/// Редактору меню копия не годится: он сохраняет день целиком, и правка
/// старой копии затёрла бы на сервере всё, что поменяли после неё, а пустой
/// день вместо неполученного — всё меню этого дня.
Future<Map<String, dynamic>> getMenuForDate(String date,
    {bool offline = true}) async {
  try {
    final response = await http
        .get(
          Uri.parse('${AppValues.baseUrl}/api/menu?date=$date'),
          headers: await authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (await handledUnauthorized(response)) {
      return {'message': 'Failure', 'items': []};
    }
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      await OfflineCache.save('menu_$date', body);
      // Две недели вокруг сегодняшнего — с запасом на меню, выложенное
      // вперёд; старее никто не открывает.
      await OfflineCache.trim('menu_', keep: 14);
      return body;
    }
    return await _cachedMenu(date, problemForStatus(response.statusCode),
        offline: offline);
  } catch (e) {
    return await _cachedMenu(date, problemOf(e), offline: offline);
  }
}

/// Меню за этот день, полученное в прошлый раз. В столовой связь ловит хуже
/// всего, а меню нужно именно там.
Future<Map<String, dynamic>> _cachedMenu(String date, LoadProblem problem,
    {required bool offline}) async {
  final saved = offline ? await OfflineCache.read('menu_$date') : null;
  if (saved != null) return saved;
  return {'message': 'Failure', 'items': [], problemKey: problem.name};
}

/// Дни, на которые меню выложено, — по ним листает вкладка «Меню».
///
/// Null — список получить не удалось и сохранённого нет: тогда экран листает
/// все дни подряд, как раньше, а не прячет меню, которое на самом деле есть.
/// Пустой набор с `all` — гость (demo.py): ему показывают меню в любой день.
Future<MenuDays?> getMenuDays() async {
  // Не «menu_…»: под этим префиксом лежат дни меню, и trim('menu_')
  // считал бы этот список одним из них.
  const key = 'menudays';
  try {
    final response = await http
        .get(
          Uri.parse('${AppValues.baseUrl}/api/menu/days'),
          headers: await authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (await handledUnauthorized(response)) return null;
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['message'] == 'Success') {
        await OfflineCache.save(key, body);
        return MenuDays.fromJson(body);
      }
    }
  } catch (_) {}
  final saved = await OfflineCache.read(key);
  return saved == null ? null : MenuDays.fromJson(saved);
}

class MenuDays {
  MenuDays({required this.all, required this.dates});

  /// Меню есть в любой день — ничего не прятать.
  final bool all;

  /// Дни с меню, по возрастанию, без времени.
  final List<DateTime> dates;

  factory MenuDays.fromJson(Map<String, dynamic> json) {
    final dates = <DateTime>[];
    for (final raw in (json['dates'] as List<dynamic>? ?? const [])) {
      final d = DateTime.tryParse(raw.toString());
      if (d != null) dates.add(DateTime(d.year, d.month, d.day));
    }
    dates.sort();
    return MenuDays(all: json['all'] == true, dates: dates);
  }
}
