import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:se_mobile/utils/theme_pref.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Тема по умолчанию — светлая везде: на телефоне, компьютере и в браузере.
/// Выбор, сделанный человеком в «Настройках», уже лежит у людей в хранилище и
/// должен пережить смену умолчания — в том числе «Как в системе».
void main() {
  Future<SharedPreferences> stored(String? name) async {
    SharedPreferences.setMockInitialValues(
        {if (name != null) 'themeMode': name});
    return SharedPreferences.getInstance();
  }

  test('ничего не выбрано — светлая', () async {
    final prefs = await stored(null);
    expect(ThemePref.read(prefs), ThemeMode.light);
    expect(ThemePref.defaultMode, ThemeMode.light);
  });

  test('свой выбор сохраняется', () async {
    for (final mode in ThemeMode.values) {
      final prefs = await stored(ThemePref.toName(mode));
      expect(ThemePref.read(prefs), mode, reason: mode.name);
    }
  });

  test('непонятная запись — как будто ничего не выбрано', () async {
    final prefs = await stored('какая-то ерунда');
    expect(ThemePref.read(prefs), ThemeMode.light);
  });
}
