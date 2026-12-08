import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'utils/role_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:se_mobile/screens/start_screen.dart';
import 'package:se_mobile/utils/app_theme.dart';
import 'package:se_mobile/utils/colors.dart';
import 'package:se_mobile/utils/localization.dart';
import 'package:se_mobile/utils/theme_pref.dart';
import 'package:se_mobile/utils/variables.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/pin_screen.dart';
import 'utils/api.dart';
import 'utils/app_lock.dart';
import 'utils/desktop.dart';
import 'utils/error_log.dart';
import 'utils/lang.dart';
import 'utils/own_password.dart';
import 'utils/section_access.dart';
import 'utils/secure_storage_helper.dart';
import 'utils/web_safe_area.dart';
import 'requests/web_handoff_request.dart';
import 'widgets/motion.dart';
import 'widgets/desktop_layout.dart';

// Firebase поднимается, только когда сборка настроена: google-services.json
// кладёт в android/app сборочная машина из секрета GOOGLE_SERVICES_JSON.
// ignore: depend_on_referenced_packages
import 'package:firebase_core/firebase_core.dart';
import 'services/fcm_service.dart';

void main() {
  // Всё, включая поднятие привязки Flutter, происходит внутри одной зоны:
  // иначе приложение встречает человека сообщением «Zone mismatch» — а
  // ловить ошибки без зоны нельзя, и именно ради этого всё затевалось.
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Экран не поворачивается: приложение свёрстано под телефон в руке, и
    // лёжа набок, например, клавиатура кода не помещалась по высоте — ноль
    // и «стереть» уходили за край. Android держит то же самое в манифесте,
    // чтобы экран не повернулся и до старта Flutter.
    //
    // У окна на компьютере ориентации нет — там и спрашивать нечего. В
    // браузере экран держит не страница, а manifest.json (для значка на
    // экране «Домой»): Safari запрет поворота из страницы не выполняет.
    if (!isDesktop && !kIsWeb) {
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }

    // Ошибку, из-за которой приложение упало у человека в цехе, иначе не
    // узнать: телефон к отладчику не подключишь. Записываем на месте, читаем
    // в «О программе». Нужны обе дороги: FlutterError ловит сбои при
    // отрисовке, зона — всё остальное, включая асинхронное.
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      ErrorLog.record(details.exception, details.stack,
          where: details.library ?? '');
    };

    // Русские названия месяцев и дней недели — и казахские, если intl их
    // знает. Прежде готовились только русские, и переключённое на казахский
    // приложение показывало «июля 2026».
    await Lang.initDates();
    await initializeSharedPreferences();

    // На компьютере уведомлений Firebase нет: настроен он только под
    // Android и iPhone, а без настройки на Windows подъём лишь ждёт отказа.
    // В браузере — тоже: веб-версия для Firebase не настроена, а без
    // настройки он грузил бы чужие скрипты лишь затем, чтобы отказать.
    // Колокольчик внутри приложения работает и там.
    if (!isDesktop && !kIsWeb) {
      try {
        await Firebase.initializeApp();
        // Не ждём: каналы уведомлений создаются, пока рисуется первый экран.
        unawaited(FcmService.setup());
      } catch (_) {
        // Сборка без google-services.json — приложение работает без
        // уведомлений на телефон; колокольчик внутри есть всегда.
      }
    }

    // Следим, сколько приложение пролежало в фоне: вернулись позже пяти
    // минут — спросим код. Наблюдателя снимать некому и незачем: он живёт
    // столько же, сколько сам процесс.
    AppLock.instance.start();

    runApp(const MyApp());
  }, (error, stack) => ErrorLog.record(error, stack));
}

late SharedPreferences prefs;

Future<void> initializeSharedPreferences() async {
  prefs = await SharedPreferences.getInstance();
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      debugShowCheckedModeBanner: false,
      // Переход страниц. На iPhone — родной купертиновский: там его ждут, и
      // он даёт смахнуть страницу от края назад. Везде ещё — короткий сдвиг
      // с проявлением (см. FadeThroughSlideTransition): без заданного
      // defaultTransition GetX берёт customTransition.
      defaultTransition: GetPlatform.isIOS ? Transition.cupertino : null,
      customTransition: FadeThroughSlideTransition(),
      transitionDuration: Motion.page,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Здесь перечислено то, что умеет сам Flutter: выбор даты, кнопки «ОК»
      // и «Отмена», меню выделения текста. Пока в списке был один русский,
      // всё это оставалось русским даже у того, кто переключил приложение на
      // казахский.
      //
      // Казахский попадает в список, только если Flutter его знает: объявить
      // язык, которого у него нет, — значит уронить экран на
      // MaterialLocalizations.of. Не знает — эти надписи останутся русскими,
      // а текст самого приложения всё равно казахский.
      supportedLocales: Lang.supported,
      title: 'SE-mobile',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      // Пока человек не выбрал сам — в браузере светлая, на телефоне и
      // компьютере как в системе (см. ThemePref); выбор — в «Настройках».
      themeMode: ThemePref.read(prefs),
      // Мышью на компьютере страницы можно и перетаскивать, как пальцем.
      scrollBehavior: isDesktop ? const DesktopScrollBehavior() : null,
      // Honour the phone's text-size setting — warehouse and canteen staff
      // often enlarge it — but cap the growth, since the denser screens
      // (payslip totals, turnstile rows) start overflowing beyond this.
      //
      // На компьютере после входа разделы — панелью слева, а раздел — справа
      // (см. DesktopLayout), а Esc работает как «назад».
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final scaled = MediaQuery(
          data: media.copyWith(
            textScaler: media.textScaler
                .clamp(minScaleFactor: 1.0, maxScaleFactor: 1.3),
          ),
          // В браузере на iPhone — отступы под полоску «домой» и вырез,
          // которых Flutter в вебе сам не знает (см. web_safe_area.dart).
          child: WebSafeArea(child: child ?? const SizedBox.shrink()),
        );
        if (!isDesktop) return scaled;
        // Esc — «назад».
        return DesktopKeys(
          navigator: () => Get.key.currentState,
          child: DesktopLayout(child: scaled),
        );
      },
      home: FutureBuilder<Map<String, String?>>(
        future: authCheck(),
        // Заставка растворяется в экран кода или входа, а не сменяется
        // им скачком.
        builder: (context, res) => AnimatedSwitcher(
          duration: Motion.page,
          switchInCurve: Motion.curve,
          child: _startScreen(res),
        ),
      ),
      locale: Lang.locale(prefs.getString(AppValues.LANG)),
      fallbackLocale: const Locale(Lang.ru),
      translations: LocaleString(),
    );
  }

  Widget _startScreen(AsyncSnapshot<Map<String, String?>> res) {
    if (res.connectionState == ConnectionState.waiting){
      return Scaffold(
        appBar: null,
        backgroundColor: AppColors.mainColor,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // В браузере — того же размера, что заставка страницы
              // (web/index.html), чтобы логотип не прыгал при подмене.
              Image.asset('assets/logo.png',
                  height: kIsWeb ? 200 : 100, color: Colors.white),
              const SizedBox(height: kIsWeb ? 40 : 24),
              const SizedBox(
                width: kIsWeb ? 48 : 36,
                height: kIsWeb ? 48 : 36,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: kIsWeb ? 5 : 2,
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      final data = res.data;
      if (data != null && data['loggedIn'] == 'true'){
        String fullName = data['fullName'] ?? '';
        String job = data['job'] ?? '';
        // Вход по коду: логин с паролем спрашивают только в первый раз
        // и после выхода. Кода ещё нет — значит, приложение обновили,
        // и придумать его нужно сейчас.
        return PinScreen(
          mode: data['hasPin'] == 'true' ? PinMode.unlock : PinMode.create,
          fullName: fullName,
          job: job,
        );
      } else {
        return const StartPage();
      }
    }
  }

  Future<Map<String, String?>> authCheck() async {
    final secure = SecureStorageHelper.instance;
    // Пароль, оставшийся в хранилище от прежних сборок: теперь он не нужен
    // ни для чего, а лежать на телефоне ему незачем.
    await secure.forgetStoredPassword();
    var isLogged = await secure.isLoggedIn();
    // Значок с экрана «Домой» на iPhone, ещё не вошедший: вход мог прийти
    // из Safari, где человек уже вошёл (web_handoff_request.dart). Тогда
    // пароль не спрашиваем — только придумать код из четырёх цифр.
    if (!isLogged && await claimLoginFromSafari()) isLogged = true;
    if (isLogged) {
      await PayrollAccess.load();
      await ManagerAccess.load();
      await SectionAccess.load();
      await OwnPassword.load();
      // Always re-read the profile: job title and department drive which
      // screens a user sees, and HR edits them server-side. Offline, the
      // cached values below are used unchanged.
      //
      // Без await: пока человек набирает код, запрос успевает пройти, и
      // экран кода не ждёт сервер. Без связи ожидание было бы десятисекундным
      // — перед тем, как спросить четыре цифры, которые сервера не требуют.
      unawaited(_refreshProfile(secure).then((mustChange) async {
        if (mustChange) await secure.markPasswordExpired();
      }));
      return {
        'loggedIn': 'true',
        'fullName': await secure.getFullName(),
        'job': await secure.getJob(),
        'hasPin': (await secure.hasPin()).toString(),
      };
    } else {
      return {'loggedIn': 'false'};
    }
  }

  /// Перечитывает имя и должность по пропуску.
  ///
  /// Раньше для этого приложение входило заново — то есть хранило на
  /// телефоне пароль и посылало его при каждом запуске. Пропуск делает то
  /// же самое и продлевается сам, а пароля на телефоне больше нет.
  ///
  /// Возвращает true, если сервер сказал, что пароль пора сменить: так
  /// узнаёт о сбросе тот, кто уже вошёл, — до этого о сбросе знал один
  /// экран входа.
  Future<bool> _refreshProfile(SecureStorageHelper secure) async {
    try {
      final r = await http
          .get(Uri.parse('${AppValues.baseUrl}/api/me'),
              headers: await authHeaders())
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return false;
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      if (b['message'] != 'Success') return false;
      await secure.saveProfile(
        fullName: (b['full_name'] as String?) ?? '',
        job: (b['job'] as String?) ?? '',
        employeeId: (b['employee_id'] as String?) ?? '',
      );
      await PayrollAccess.save(b['payroll'] == true);
      final manager = b['manager'];
      await ManagerAccess.save(manager is bool ? manager : null);
      // «Отпуск», «Задачи» и др. пока видят только ОИТиС и ОБиНУ.
      await SectionAccess.saveDepartment(b['department'] as String?);
      // Своего пароля нет у вошедшего с телефона или из браузера по
      // одноразовому коду: «Настройки» предлагают его задать. Старый сервер
      // поля не шлёт.
      final hasPassword = b['has_password'];
      if (hasPassword is bool) await OwnPassword.save(hasPassword);
      return b['must_change_password'] == true;
    } catch (_) {
      // Без связи работаем на сохранённом: код и пропуск лежат на телефоне.
      return false;
    }
  }
}
