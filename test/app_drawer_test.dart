import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:se_mobile/utils/localization.dart';
import 'package:se_mobile/utils/section_access.dart';
import 'package:se_mobile/widgets/app_drawer.dart';

/// Боковое меню: группы без заголовков, рядом — то, что по смыслу вместе.
void main() {
  Future<List<String>> labels(WidgetTester tester, String job,
      {bool? pilot = true}) async {
    SectionAccess.pilot.value = pilot;
    addTearDown(() => SectionAccess.pilot.value = null);
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues(
        {'fullName': 'Иванов Иван Иванович', 'job': job});
    await tester.pumpWidget(GetMaterialApp(
      translations: LocaleString(),
      locale: const Locale('ru'),
      home: const Scaffold(body: AppDrawer()),
    ));
    await tester.pump();
    await tester.pump();
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    return [for (final tile in tiles) (tile.title as Text).data!];
  }

  testWidgets('у начальника: проходы отдела — сразу под «Турникетом»',
      (tester) async {
    expect(await labels(tester, 'Начальник цеха'), [
      'Главная',
      'Турникет',
      'Отчёт по сотрудникам',
      'Зарплата',
      'Отпуск',
      'Меню',
      'Новости',
      'Справочник',
      'Задачи',
      'Командировки',
      'Медосмотры',
      'Техника и отключения',
      'Настройки',
      'Выйти',
    ]);
    // Ни заголовков групп, ни черт между ними.
    expect(find.byType(Divider), findsOneWidget); // только над «Выйти»
    for (final header in ['РУКОВОДИТЕЛЮ', 'ПРЕДПРИЯТИЕ', 'МОИ ДЕЛА']) {
      expect(find.text(header), findsNothing);
    }
  });

  testWidgets('у сотрудника пункта начальника нет', (tester) async {
    final items = await labels(tester, 'Слесарь');
    expect(items, isNot(contains('Отчёт по сотрудникам')));
    expect(items.take(3), ['Главная', 'Турникет', 'Зарплата']);
  });

  const pilotSections = [
    'Отпуск',
    'Задачи',
    'Командировки',
    'Медосмотры',
    'Техника и отключения',
  ];

  testWidgets('вне ОИТиС и ОБиНУ пять разделов скрыты', (tester) async {
    final items = await labels(tester, 'Начальник цеха', pilot: false);
    for (final hidden in pilotSections) {
      expect(items, isNot(contains(hidden)));
    }
    expect(items, [
      'Главная',
      'Турникет',
      'Отчёт по сотрудникам',
      'Зарплата',
      'Меню',
      'Новости',
      'Справочник',
      'Настройки',
      'Выйти',
    ]);
  });

  testWidgets('пока отдел не известен — тоже скрыты', (tester) async {
    final items = await labels(tester, 'Слесарь', pilot: null);
    for (final hidden in pilotSections) {
      expect(items, isNot(contains(hidden)));
    }
  });

  testWidgets('администратор системы видит всё', (tester) async {
    final items =
        await labels(tester, 'Администратор системы', pilot: false);
    expect(items, containsAll(pilotSections.skip(1)));
  });

  test('ОИТиС и ОБиНУ — по названию подразделения', () {
    expect(
        isPilotDepartment('Отдел информационных технологий и связи (ОИТиС)'),
        isTrue);
    expect(
        isPilotDepartment(
            'Отдел бухгалтерского и налогового учета (ОБиНУ)'),
        isTrue);
    expect(isPilotDepartment('ОБиНУ'), isTrue);
    expect(isPilotDepartment('Цех №1'), isFalse);
    expect(isPilotDepartment(''), isFalse);
  });
}
