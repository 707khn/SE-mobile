/// Надписи защиты входа: вкладка «Безопасность» в админ-панели и ответы
/// входа про закрытую учётку, закрытый адрес и просроченный код.
const Map<String, String> securityStringsKk = {
  'admin_tab_security': 'Қауіпсіздік',
  // Кіру
  'login_blocked_title': 'Кіру бұғатталды',
  'login_blocked_hint': 'Бұл есептік жазбаның құпиясөзі қатарынан 10 рет '
      'қате енгізілді, сондықтан іріктеуден қорғау үшін кіру жабылды. '
      'Ашу үшін ОИТиС-ке хабарласыңыз.',
  'login_ip_blocked_wait': 'Сіздің мекенжайыңыздан құпиясөз тым көп рет қате '
      'енгізілді, ол уақытша жабылды. @minutes мин. кейін қайталаңыз.',
  'login_ip_blocked_soon': 'Сіздің мекенжайыңыздан құпиясөз тым көп рет қате '
      'енгізілді, ол уақытша жабылды. Сәлден кейін қайталаңыз.',
  'login_code_expired_title': 'Кодтың мерзімі өтті',
  'login_code_expired_hint': 'ОИТиС берген код 7 күн жарамды. ОИТиС-тен '
      'жаңа код сұраңыз.',
  // Журнал
  'sec_result_ok': 'кірді',
  'sec_result_wrong': 'қате құпиясөз',
  'sec_result_unknown': 'мұндай логин жоқ',
  'sec_result_locked': 'құлып',
  'sec_result_blocked': 'бұғатталған',
  'sec_result_expired': 'код ескірген',
  'sec_channel_login': 'қосымша',
  'sec_channel_upload': 'компьютерден жүктеу',
  'sec_channel_password': 'құпиясөзді ауыстыру',
  'sec_channel_qr': 'компьютерге QR арқылы',
  'sec_channel_handoff': 'iPhone белгішесі',
  'sec_blocked_accounts': 'Бұғатталған есептік жазбалар',
  'sec_blocked_ips': 'Жабық мекенжайлар',
  'sec_locked_accounts': 'Уақытша құлыпта',
  'sec_top_ips': 'Қате көп мекенжайлар (тәулік)',
  'sec_journal': 'Кіру журналы',
  'sec_journal_empty': 'Тәулік ішінде жазба жоқ',
  'sec_attack_title': 'Құпиясөз іріктеуге ұқсайды',
  'sec_attack_body': 'Соңғы сағатта @accounts есептік жазба бойынша '
      '@ips мекенжайдан @failures қате кіру.',
  'sec_last_day': 'Соңғы тәулік',
  'sec_ok_count': 'Кірулер: @count (@people адам)',
  'sec_failed_count': 'Қате құпиясөз: @count — @accounts есептік жазба, '
      '@ips мекенжай',
  'sec_codes': 'Берілген кодтар: әрекетте @active, мерзімі өткен @expired '
      '(код @days күн жарамды)',
  'sec_rules': 'Ереже: есептік жазба қатарынан @block қате құпиясөзден кейін '
      'бұғатталады, мекенжай — сағатына @ip қатеден кейін @minutes минутқа '
      'жабылады. Хабар Telegram-ға келеді.',
  'sec_blocked_line': 'логин @login · @when бұғатталды · қатарынан @count қате',
  'sec_unblock': 'Бұғаттан шығару',
  'sec_unblock_confirm': '@name есептік жазбасын бұғаттан шығарасыз ба? '
      'Егер құпиясөзді бөтен адам іріктесе, алдымен құпиясөзді қалпына '
      'келтірген дұрыс.',
  'sec_unblocked': '@name бұғаттан шығарылды',
  'sec_ip_line': '@until дейін жабық · @failures қате · жабық кезде '
      '@refused әрекет',
  'sec_open_ip': 'Ашу',
  'sec_open_ip_confirm': '@ip мекенжайын мерзімінен бұрын ашасыз ба?',
  'sec_ip_opened': '@ip мекенжайы ашылды',
  'sec_locked_line': '@name — тағы @minutes мин., қатарынан @count қате',
  'sec_badge_blocked': 'жабық',
  'sec_badge_trusted': 'сенімді',
  'sec_top_line': '@failures қате · @accounts логин · соңғысы @when',
  'sec_filter_all': 'Барлығы',
  'sec_filter_failed': 'Сәтсіз',
  'sec_filter_ok': 'Сәтті',
};

const Map<String, String> securityStringsRu = {
  'admin_tab_security': 'Безопасность',
  // Вход
  'login_blocked_title': 'Вход заблокирован',
  'login_blocked_hint': 'Пароль к этой учётной записи 10 раз подряд введён '
      'неверно, и вход закрыт для защиты от подбора. Чтобы открыть, '
      'обратитесь в ОИТиС.',
  'login_ip_blocked_wait': 'С вашего адреса слишком много раз ввели неверный '
      'пароль, и вход с него закрыт на время. Попробуйте через @minutes мин.',
  'login_ip_blocked_soon': 'С вашего адреса слишком много раз ввели неверный '
      'пароль, и вход с него закрыт на время. Попробуйте немного позже.',
  'login_code_expired_title': 'Срок кода истёк',
  'login_code_expired_hint': 'Код из ОИТиС действует 7 дней. Попросите в '
      'ОИТиС новый код.',
  // Журнал
  'sec_result_ok': 'вошёл',
  'sec_result_wrong': 'неверный пароль',
  'sec_result_unknown': 'нет такого логина',
  'sec_result_locked': 'замок',
  'sec_result_blocked': 'заблокирована',
  'sec_result_expired': 'код просрочен',
  'sec_channel_login': 'приложение',
  'sec_channel_upload': 'загрузка с компьютера',
  'sec_channel_password': 'смена пароля',
  'sec_channel_qr': 'QR на компьютер',
  'sec_channel_handoff': 'значок iPhone',
  'sec_blocked_accounts': 'Заблокированные учётки',
  'sec_blocked_ips': 'Закрытые адреса',
  'sec_locked_accounts': 'На временном замке',
  'sec_top_ips': 'Адреса с ошибками (за сутки)',
  'sec_journal': 'Журнал входов',
  'sec_journal_empty': 'За сутки записей нет',
  'sec_attack_title': 'Похоже на подбор паролей',
  'sec_attack_body': 'За последний час @failures неверных входов по '
      '@accounts учёткам с @ips адресов.',
  'sec_last_day': 'Последние сутки',
  'sec_ok_count': 'Входов: @count (@people чел.)',
  'sec_failed_count': 'Неверных паролей: @count — по @accounts учёткам, '
      'с @ips адресов',
  'sec_codes': 'Выданных кодов действует: @active, просрочено: @expired '
      '(код живёт @days дн.)',
  'sec_rules': 'Правила: учётка блокируется после @block неверных паролей '
      'подряд, адрес закрывается на @minutes мин. после @ip ошибок за час. '
      'Сигналы приходят в Telegram.',
  'sec_blocked_line': 'логин @login · заблокирована @when · ошибок подряд: '
      '@count',
  'sec_unblock': 'Разблокировать',
  'sec_unblock_confirm': 'Разблокировать учётку @name? Если пароль '
      'подбирал чужой, лучше сначала сбросить пароль.',
  'sec_unblocked': '@name разблокирован(а)',
  'sec_ip_line': 'закрыт до @until · ошибок: @failures · попыток, пока '
      'закрыт: @refused',
  'sec_open_ip': 'Открыть',
  'sec_open_ip_confirm': 'Открыть вход с адреса @ip раньше срока?',
  'sec_ip_opened': 'Адрес @ip открыт',
  'sec_locked_line': '@name — ещё @minutes мин., ошибок подряд: @count',
  'sec_badge_blocked': 'закрыт',
  'sec_badge_trusted': 'доверенный',
  'sec_top_line': 'ошибок: @failures · логинов: @accounts · последняя @when',
  'sec_filter_all': 'Все',
  'sec_filter_failed': 'Неудачные',
  'sec_filter_ok': 'Удачные',
};
