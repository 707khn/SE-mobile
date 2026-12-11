import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../requests/admin_security_request.dart';
import '../utils/app_theme.dart';
import '../utils/colors.dart';
import '../utils/load_problem.dart';
import '../widgets/load_error_view.dart';
import '../widgets/skeleton.dart';

/// Вкладка «Безопасность» в админ-панели.
///
/// Кто входит в приложение и откуда, кто ошибается паролем, похоже ли это
/// на подбор, что закрыто: учётки — после десяти неверных паролей подряд,
/// адреса — после двадцати за час. Отсюда же их открывают. О том же сервер
/// сам пишет в Telegram (alerts.py), а здесь — подробности.
class AdminSecurityTab extends StatefulWidget {
  const AdminSecurityTab({Key? key}) : super(key: key);

  @override
  State<AdminSecurityTab> createState() => AdminSecurityTabState();
}

class AdminSecurityTabState extends State<AdminSecurityTab>
    with AutomaticKeepAliveClientMixin {
  SecurityReport? _report;
  bool _loading = true;
  bool _failed = false;
  LoadProblem? _problem;
  String _filter = 'all';
  bool _busy = false;

  static const _red = Color(0xFFC62828);
  static const _orange = Color(0xFFE65100);
  static const _brown = Color(0xFF8D6E63);

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final report = await fetchSecurity(result: _filter);
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
        _problem = problemOfAny(e);
      });
    }
  }

  static String resultLabel(String result) => switch (result) {
        'ok' => 'sec_result_ok'.tr,
        'wrong' => 'sec_result_wrong'.tr,
        'unknown' => 'sec_result_unknown'.tr,
        'locked' => 'sec_result_locked'.tr,
        'blocked' => 'sec_result_blocked'.tr,
        'expired' => 'sec_result_expired'.tr,
        _ => result,
      };

  static String channelLabel(String channel) => switch (channel) {
        'login' => 'sec_channel_login'.tr,
        'upload' => 'sec_channel_upload'.tr,
        'change_password' => 'sec_channel_password'.tr,
        'qr' => 'sec_channel_qr'.tr,
        'handoff' => 'sec_channel_handoff'.tr,
        _ => channel,
      };

  static (IconData, Color) _look(String result) => switch (result) {
        'ok' => (Icons.login, AppColors.mainColor),
        'locked' => (Icons.lock_clock_outlined, _orange),
        'blocked' => (Icons.block, _red),
        'expired' => (Icons.timer_off_outlined, _brown),
        _ => (Icons.error_outline, _red),
      };

  String _when(DateTime? at) =>
      at == null ? '' : DateFormat('dd.MM HH:mm').format(at);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading && _report == null) {
      return const SkeletonList(rows: 8, hasLeading: true);
    }
    if (_failed && _report == null) {
      return LoadErrorView(problem: _problem, onRetry: reload);
    }
    final r = _report!;
    return RefreshIndicator(
      color: context.accentColor,
      onRefresh: reload,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (r.attack) _attackCard(r),
          _summaryCard(r),
          if (r.blockedAccounts.isNotEmpty) ...[
            _header('sec_blocked_accounts'.tr),
            ...r.blockedAccounts.map(_blockedAccountCard),
          ],
          if (r.blockedIps.isNotEmpty) ...[
            _header('sec_blocked_ips'.tr),
            ...r.blockedIps.map(_blockedIpCard),
          ],
          if (r.lockedAccounts.isNotEmpty) ...[
            _header('sec_locked_accounts'.tr),
            ...r.lockedAccounts.map(_lockedCard),
          ],
          if (r.topIps.isNotEmpty) ...[
            _header('sec_top_ips'.tr),
            _card(child: Column(children: r.topIps.map(_topIpRow).toList())),
          ],
          _header('sec_journal'.tr),
          _filters(),
          if (r.events.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text('sec_journal_empty'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.mutedColor)),
            ),
          ...r.events.map(_eventRow),
        ],
      ),
    );
  }

  Widget _card({required Widget child, Color? tint}) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tint ?? context.cardSurface,
          borderRadius: BorderRadius.circular(10),
          boxShadow: context.cardShadow,
        ),
        child: child,
      );

  Widget _header(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
        child: Text(text,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: context.mutedColor)),
      );

  Widget _line(IconData icon, Color color, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          ],
        ),
      );

  Widget _attackCard(SecurityReport r) => _card(
        tint: _red.withValues(alpha: 0.10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.warning_amber_rounded, color: _red, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('sec_attack_title'.tr,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _red)),
                  const SizedBox(height: 2),
                  Text(
                      'sec_attack_body'.trParams({
                        'failures': '${r.attackFailures}',
                        'accounts': '${r.attackAccounts}',
                        'ips': '${r.attackIps}',
                      }),
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _summaryCard(SecurityReport r) => _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('sec_last_day'.tr,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            _line(
                Icons.login,
                AppColors.mainColor,
                'sec_ok_count'.trParams(
                    {'count': '${r.okCount}', 'people': '${r.people}'})),
            _line(
                Icons.error_outline,
                r.failed > 0 ? _red : AppColors.mainColor,
                'sec_failed_count'.trParams({
                  'count': '${r.failed}',
                  'accounts': '${r.failedAccounts}',
                  'ips': '${r.failedIps}',
                })),
            _line(
                Icons.vpn_key_outlined,
                r.codesExpired > 0 ? _brown : AppColors.mainColor,
                'sec_codes'.trParams({
                  'active': '${r.codesActive}',
                  'expired': '${r.codesExpired}',
                  'days': '${r.codeDays}',
                })),
            const SizedBox(height: 6),
            Text(
                'sec_rules'.trParams({
                  'block': '${r.blockAfter}',
                  'ip': '${r.ipLimit}',
                  'minutes': '${r.ipBlockMinutes}',
                }),
                style: TextStyle(fontSize: 12, color: context.mutedColor)),
          ],
        ),
      );

  Widget _blockedAccountCard(GuardedAccount a) => _card(
        child: Row(
          children: [
            const CircleAvatar(
              radius: 18,
              backgroundColor: Color(0x1FC62828),
              child: Icon(Icons.block, size: 18, color: _red),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.name.isEmpty ? a.login : a.name,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600)),
                  Text(
                      'sec_blocked_line'.trParams({
                        'login': a.login,
                        'when': _when(a.blockedAt),
                        'count': '${a.failedAttempts}',
                      }),
                      style:
                          TextStyle(fontSize: 12, color: context.mutedColor)),
                ],
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => _unblockAccount(a),
              child: Text('sec_unblock'.tr),
            ),
          ],
        ),
      );

  Widget _blockedIpCard(BlockedAddress b) => _card(
        child: Row(
          children: [
            const CircleAvatar(
              radius: 18,
              backgroundColor: Color(0x1FE65100),
              child: Icon(Icons.public_off, size: 18, color: _orange),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(b.ip,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600)),
                  Text(
                      'sec_ip_line'.trParams({
                        'until': b.until == null
                            ? ''
                            : DateFormat('HH:mm').format(b.until!),
                        'failures': '${b.failures}',
                        'refused': '${b.refused}',
                      }),
                      style:
                          TextStyle(fontSize: 12, color: context.mutedColor)),
                ],
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => _unblockIp(b),
              child: Text('sec_open_ip'.tr),
            ),
          ],
        ),
      );

  Widget _lockedCard(GuardedAccount a) => _card(
        child: _line(
            Icons.lock_clock_outlined,
            _orange,
            'sec_locked_line'.trParams({
              'name': a.name.isEmpty ? a.login : '${a.name} (${a.login})',
              'minutes': '${(a.seconds + 59) ~/ 60}',
              'count': '${a.failedAttempts}',
            })),
      );

  Widget _topIpRow(SuspiciousAddress s) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SelectableText(s.ip,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      if (s.blocked) _badge('sec_badge_blocked'.tr, _orange),
                      if (s.trusted)
                        _badge('sec_badge_trusted'.tr, AppColors.mainColor),
                    ],
                  ),
                  Text(
                      'sec_top_line'.trParams({
                        'failures': '${s.failures}',
                        'accounts': '${s.accounts}',
                        'when': _when(s.lastAt),
                      }),
                      style:
                          TextStyle(fontSize: 12, color: context.mutedColor)),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: color)),
      );

  Widget _filters() {
    Widget chip(String value, String label) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            label: Text(label),
            selected: _filter == value,
            onSelected: (_) {
              if (_filter == value) return;
              setState(() => _filter = value);
              reload();
            },
          ),
        );
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          chip('all', 'sec_filter_all'.tr),
          chip('failed', 'sec_filter_failed'.tr),
          chip('ok', 'sec_filter_ok'.tr),
        ],
      ),
    );
  }

  Widget _eventRow(LoginEventRow e) {
    final (icon, color) = _look(e.result);
    final muted = TextStyle(fontSize: 12, color: context.mutedColor);
    return _card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(e.name.isEmpty ? e.login : e.name,
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600)),
                    _badge(resultLabel(e.result), color),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                    [
                      _when(e.at),
                      if (e.name.isNotEmpty) '${'login'.tr}: ${e.login}',
                      channelLabel(e.channel),
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: muted),
                SelectableText(
                    [e.ip, if (e.agent.isNotEmpty) e.agent].join(' · '),
                    style: muted),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Действия ─────────────────────────────────────────────────────────────

  Future<bool> _confirm(String title, String text, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('cancel'.tr)),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run(Future<LoadProblem?> Function() action, String done) async {
    setState(() => _busy = true);
    final problem = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) {
      final (title, hint) = problemTexts(problem);
      Get.snackbar(title, hint,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(12));
      return;
    }
    HapticFeedback.mediumImpact();
    Get.snackbar(done, '',
        snackPosition: SnackPosition.BOTTOM,
        margin: const EdgeInsets.all(12));
    reload();
  }

  Future<void> _unblockAccount(GuardedAccount a) async {
    final name = a.name.isEmpty ? a.login : a.name;
    final ok = await _confirm('sec_unblock'.tr,
        'sec_unblock_confirm'.trParams({'name': name}), 'sec_unblock'.tr);
    if (!ok) return;
    await _run(() => unblockAccount(a.login),
        'sec_unblocked'.trParams({'name': name}));
  }

  Future<void> _unblockIp(BlockedAddress b) async {
    final ok = await _confirm('sec_open_ip'.tr,
        'sec_open_ip_confirm'.trParams({'ip': b.ip}), 'sec_open_ip'.tr);
    if (!ok) return;
    await _run(() => unblockAddress(b.ip),
        'sec_ip_opened'.trParams({'ip': b.ip}));
  }
}
