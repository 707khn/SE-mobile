import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/api.dart';
import '../utils/load_problem.dart';
import '../utils/variables.dart';

DateTime? _time(Object? value) =>
    DateTime.tryParse((value as String?) ?? '')?.toLocal();

int _int(Object? value) => (value as num?)?.toInt() ?? 0;

/// Одна попытка входа из журнала.
class LoginEventRow {
  const LoginEventRow({
    required this.at,
    required this.login,
    required this.name,
    required this.ip,
    required this.result,
    required this.channel,
    required this.agent,
  });

  final DateTime? at;

  /// Как набрали логин: при подборе это может быть и несуществующий.
  final String login;

  /// ФИО, если логин настоящий.
  final String name;
  final String ip;

  /// ok, wrong, unknown, locked, blocked, expired.
  final String result;

  /// login, upload, change_password, qr, handoff.
  final String channel;

  /// Сборка приложения или браузер — скрипт видно сразу.
  final String agent;

  bool get ok => result == 'ok';

  factory LoginEventRow.fromJson(Map<String, dynamic> json) => LoginEventRow(
        at: _time(json['at']),
        login: (json['login'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        ip: (json['ip'] as String?) ?? '',
        result: (json['result'] as String?) ?? '',
        channel: (json['channel'] as String?) ?? 'login',
        agent: (json['agent'] as String?) ?? '',
      );
}

/// Учётка, закрытая насовсем или на время.
class GuardedAccount {
  const GuardedAccount({
    required this.login,
    required this.name,
    required this.failedAttempts,
    this.blockedAt,
    this.seconds = 0,
  });

  final String login;
  final String name;
  final int failedAttempts;

  /// Когда закрыта насовсем — для закрытых после десяти неудач.
  final DateTime? blockedAt;

  /// Сколько секунд ещё держит временный замок.
  final int seconds;

  factory GuardedAccount.fromJson(Map<String, dynamic> json) => GuardedAccount(
        login: (json['login'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        failedAttempts: _int(json['failed_attempts']),
        blockedAt: _time(json['blocked_at']),
        seconds: _int(json['seconds']),
      );
}

/// Закрытый адрес.
class BlockedAddress {
  const BlockedAddress({
    required this.ip,
    required this.until,
    required this.failures,
    required this.refused,
  });

  final String ip;
  final DateTime? until;
  final int failures;

  /// Сколько попыток пришло, пока адрес закрыт.
  final int refused;

  factory BlockedAddress.fromJson(Map<String, dynamic> json) => BlockedAddress(
        ip: (json['ip'] as String?) ?? '',
        until: _time(json['blocked_until']),
        failures: _int(json['failures']),
        refused: _int(json['refused']),
      );
}

/// Адрес, с которого чаще всего ошибаются.
class SuspiciousAddress {
  const SuspiciousAddress({
    required this.ip,
    required this.failures,
    required this.accounts,
    required this.lastAt,
    required this.blocked,
    required this.trusted,
  });

  final String ip;
  final int failures;

  /// Сколько разных логинов с него пробовали.
  final int accounts;
  final DateTime? lastAt;
  final bool blocked;
  final bool trusted;

  factory SuspiciousAddress.fromJson(Map<String, dynamic> json) =>
      SuspiciousAddress(
        ip: (json['ip'] as String?) ?? '',
        failures: _int(json['failures']),
        accounts: _int(json['accounts']),
        lastAt: _time(json['last_at']),
        blocked: json['blocked'] == true,
        trusted: json['trusted'] == true,
      );
}

/// Всё для вкладки «Безопасность».
class SecurityReport {
  const SecurityReport({
    required this.hours,
    required this.okCount,
    required this.people,
    required this.failed,
    required this.failedAccounts,
    required this.failedIps,
    required this.codesActive,
    required this.codesExpired,
    required this.attack,
    required this.attackFailures,
    required this.attackAccounts,
    required this.attackIps,
    required this.blockAfter,
    required this.ipLimit,
    required this.ipBlockMinutes,
    required this.codeDays,
    required this.blockedAccounts,
    required this.lockedAccounts,
    required this.blockedIps,
    required this.topIps,
    required this.events,
  });

  final int hours;
  final int okCount;
  final int people;
  final int failed;
  final int failedAccounts;
  final int failedIps;
  final int codesActive;
  final int codesExpired;

  /// Похоже на подбор: за последний час много ошибок.
  final bool attack;
  final int attackFailures;
  final int attackAccounts;
  final int attackIps;

  final int blockAfter;
  final int ipLimit;
  final int ipBlockMinutes;
  final int codeDays;

  final List<GuardedAccount> blockedAccounts;
  final List<GuardedAccount> lockedAccounts;
  final List<BlockedAddress> blockedIps;
  final List<SuspiciousAddress> topIps;
  final List<LoginEventRow> events;

  factory SecurityReport.fromJson(Map<String, dynamic> json) {
    final stats = (json['stats'] as Map?) ?? const {};
    final attack = (json['attack'] as Map?) ?? const {};
    final rules = (json['rules'] as Map?) ?? const {};
    List<T> list<T>(String key, T Function(Map<String, dynamic>) parse) =>
        ((json[key] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => parse(e.cast<String, dynamic>()))
            .toList();
    return SecurityReport(
      hours: _int(json['hours']),
      okCount: _int(stats['ok']),
      people: _int(stats['people']),
      failed: _int(stats['failed']),
      failedAccounts: _int(stats['failed_accounts']),
      failedIps: _int(stats['failed_ips']),
      codesActive: _int(stats['codes_active']),
      codesExpired: _int(stats['codes_expired']),
      attack: attack['active'] == true,
      attackFailures: _int(attack['failures']),
      attackAccounts: _int(attack['accounts']),
      attackIps: _int(attack['ips']),
      blockAfter: _int(rules['block_after']),
      ipLimit: _int(rules['ip_limit']),
      ipBlockMinutes: _int(rules['ip_block_minutes']),
      codeDays: _int(rules['code_days']),
      blockedAccounts: list('blocked_accounts', GuardedAccount.fromJson),
      lockedAccounts: list('locked_accounts', GuardedAccount.fromJson),
      blockedIps: list('blocked_ips', BlockedAddress.fromJson),
      topIps: list('top_ips', SuspiciousAddress.fromJson),
      events: list('events', LoginEventRow.fromJson),
    );
  }
}

/// [result]: all, failed или ok.
Future<SecurityReport> fetchSecurity({String result = 'all'}) async {
  final response = await http
      .get(
          Uri.parse('${AppValues.baseUrl}/api/admin/security'
              '?hours=24&limit=300&result=$result'),
          headers: await authHeaders())
      .timeout(const Duration(seconds: 30));
  if (await handledUnauthorized(response)) {
    throw const LoadFailure(LoadProblem.denied);
  }
  if (response.statusCode != 200) {
    throw LoadFailure(problemForStatus(response.statusCode),
        'HTTP ${response.statusCode}');
  }
  return SecurityReport.fromJson(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
}

Future<LoadProblem?> _post(String path, Map<String, dynamic> body) async {
  try {
    final response = await http
        .post(Uri.parse('${AppValues.baseUrl}$path'),
            headers: await authHeaders(), body: jsonEncode(body))
        .timeout(const Duration(seconds: 20));
    if (await handledUnauthorized(response)) return LoadProblem.denied;
    if (response.statusCode != 200) {
      return problemForStatus(response.statusCode);
    }
    return null;
  } catch (e) {
    return problemOf(e);
  }
}

/// Открыть учётку, закрытую после десяти неудач. null — получилось.
Future<LoadProblem?> unblockAccount(String login) =>
    _post('/api/admin/security/accounts/${Uri.encodeComponent(login)}/unblock',
        const {});

/// Открыть адрес раньше срока. null — получилось.
Future<LoadProblem?> unblockAddress(String ip) =>
    _post('/api/admin/security/ips/unblock', {'ip': ip});
