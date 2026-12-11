"""Защита входа от подбора — всё, что сверх замка на учётную запись.

Замок на учётке (_lock_delay в app.py) закрывает вход на минуту после пяти
неудач подряд и удваивает срок до получаса. Против одного человека этого
хватает, но у него две дыры:

1. Подбор «вширь». Счётчик свой у каждой учётки, и подборщик, который
   пробует по одному коду на каждой из пятисот, в замок почти не упирается:
   около сорока восьми попыток в сутки на учётку, и ни одна не заперта
   надолго. Поэтому ошибки считаются ещё и по адресу: двадцать неверных
   паролей за час с одного адреса — и адрес закрыт на час, для всех
   учёток, с верным паролем тоже.

2. Подбор «вглубь», растянутый во времени. Замок отпирается сам, и за
   месяц на одной учётке набегает полторы тысячи попыток. Поэтому после
   десяти неудач подряд учётка закрывается насовсем — до администратора
   («Безопасность» в админ-панели) или сброса пароля. Именно «подряд», а не
   «за час»: подборщик, делающий девять попыток в час, иначе не попался бы
   никогда. Именованные учётки (admin, review) так не закрываются: пароль у
   них — четырнадцать случайных знаков, подбирать нечего, а закрытие дало
   бы любому способ запереть администратора одним логином «admin».

Ещё здесь журнал входов (LoginEvent): кто, откуда, чем кончилось, — для
вкладки «Безопасность», и сигналы администратору (problems → колокольчик
и Telegram через alerts.py).

Откуда адрес. gunicorn слушает только 127.0.0.1, к нему ходит один nginx,
и настоящий адрес лежит в X-Real-IP. Запрос без этого заголовка с самого
сервера — это скрипт на сервере или проверка здоровья: его не закрываем.
"""

import ipaddress
import logging
import os
import time
from datetime import datetime, timedelta, timezone

from flask import g, has_request_context, jsonify, request
from sqlalchemy import func

from models import (db, BlockedIp, Employee, LoginEvent, UserAccount,
                    CODE_LIFETIME_DAYS)

# Сколько неудач подряд — и учётка закрыта до администратора.
BLOCK_AFTER = 10

# Двадцать неверных паролей за час с одного адреса — адрес закрыт на час.
# Весь завод выходит в интернет через один адрес, а телефоны — через общие
# адреса операторов, поэтому порог с запасом: столько ошибок за час люди
# сами не наберут, а подборщику двадцать попыток в час — ничто.
IP_LIMIT = 20
IP_WINDOW = timedelta(hours=1)
IP_BLOCK = timedelta(hours=1)

# Когда сигналить «похоже на подбор»: за последний час столько неверных
# паролей по всем учёткам или столько разных учёток с ошибками.
ATTACK_FAILURES = 30
ATTACK_ACCOUNTS = 15

# Сколько хранить журнал. Три месяца хватает, чтобы разобрать любой случай.
KEEP_EVENTS = timedelta(days=90)

# Что считается неверным паролем для замка на адрес. Попытки в закрытую
# учётку сюда не входят: пароль в них не проверяется, а человек, который
# жмёт «Войти» в запертую учётку, не должен запереть ещё и весь адрес.
FAILED = ('wrong', 'unknown')

_LOOPBACK = {'127.0.0.1', '::1', ''}
_last_prune = 0.0


def _utc(value):
    return value.replace(tzinfo=timezone.utc).isoformat() if value else None


def _now():
    return datetime.utcnow()


# ── Откуда пришли ─────────────────────────────────────────────────────────


def client_ip():
    """Адрес человека: из X-Real-IP, если запрос пришёл через nginx.

    Вне запроса (скрипт на сервере зовёт проверку пароля сам) — пусто:
    это сам сервер, его не закрываем.
    """
    if not has_request_context():
        return ''
    remote = (request.remote_addr or '').strip()
    if remote in _LOOPBACK:
        real = (request.headers.get('X-Real-IP') or '').strip()
        if real:
            try:
                return str(ipaddress.ip_address(real))
            except ValueError:
                return remote
    return remote


def _trusted_networks():
    nets = []
    for part in (os.environ.get('LOGIN_TRUSTED_IPS') or '').split(','):
        part = part.strip()
        if not part:
            continue
        try:
            nets.append(ipaddress.ip_network(part, strict=False))
        except ValueError:
            logging.warning('LOGIN_TRUSTED_IPS: не адрес — %r', part)
    return nets


def trusted(ip):
    """Адрес, который не закрываем: сам сервер и LOGIN_TRUSTED_IPS."""
    if ip in _LOOPBACK:
        return True
    try:
        address = ipaddress.ip_address(ip)
    except ValueError:
        return False
    return any(address in net for net in _trusted_networks())


def _agent():
    if not has_request_context():
        return None
    version = (request.headers.get('X-App-Version') or '').strip()[:20]
    agent = (request.headers.get('User-Agent') or '').strip()
    text = f'SE-mobile {version} · {agent}' if version else agent
    return text[:160] or None


# ── Журнал ────────────────────────────────────────────────────────────────


def _clean_login(login):
    text = ''.join(ch for ch in (login or '') if ch.isprintable()).strip()
    return text[:50]


def record(login, result, channel, employee_id=None, ip=None):
    """Пишет попытку входа в журнал. Сбой журнала входу не мешает."""
    global _last_prune
    try:
        db.session.add(LoginEvent(
            created_at=_now(), login=_clean_login(login),
            employee_id=employee_id, ip=ip if ip is not None else client_ip(),
            result=result, channel=channel, agent=_agent()))
        db.session.commit()
    except Exception as e:
        db.session.rollback()
        logging.warning('Журнал входов: не записалось: %s', e)
        return
    # Подчищаем старое раз в час на процесс — не на каждый вход.
    if time.monotonic() - _last_prune > 3600:
        _last_prune = time.monotonic()
        try:
            LoginEvent.query.filter(
                LoginEvent.created_at < _now() - KEEP_EVENTS).delete(
                synchronize_session=False)
            BlockedIp.query.filter(
                BlockedIp.blocked_until < _now() - KEEP_EVENTS).delete(
                synchronize_session=False)
            db.session.commit()
        except Exception as e:
            db.session.rollback()
            logging.warning('Журнал входов: не подчистился: %s', e)


# ── Замок на адрес ────────────────────────────────────────────────────────


def ip_block_left(ip):
    """Сколько секунд ещё закрыт адрес, или 0."""
    if trusted(ip):
        return 0
    row = db.session.get(BlockedIp, ip)
    if row is None:
        return 0
    left = (row.blocked_until - _now()).total_seconds()
    return int(left) + 1 if left > 0 else 0


def note_refused(ip):
    try:
        BlockedIp.query.filter_by(ip=ip).update(
            {BlockedIp.refused: BlockedIp.refused + 1},
            synchronize_session=False)
        db.session.commit()
    except Exception:
        db.session.rollback()


def after_failure(ip):
    """Неверный пароль с адреса: не пора ли его закрыть."""
    if trusted(ip):
        return
    now = _now()
    try:
        row = db.session.get(BlockedIp, ip)
        # Считаем с конца прежнего закрытия: иначе адрес, открытый
        # администратором, закрылся бы снова первой же ошибкой — по тем же
        # двадцати, что закрыли его в прошлый раз.
        since = now - IP_WINDOW
        if row is not None and row.blocked_until > since:
            since = row.blocked_until
        failures = LoginEvent.query.filter(
            LoginEvent.ip == ip, LoginEvent.result.in_(FAILED),
            LoginEvent.created_at > since).count()
        if failures < IP_LIMIT:
            return
        if row is None:
            row = BlockedIp(ip=ip)
            db.session.add(row)
        row.created_at = now
        row.blocked_until = now + IP_BLOCK
        row.failures = failures
        row.refused = 0
        db.session.commit()
        logging.warning('Вход с адреса %s закрыт на %s: %d неверных паролей '
                        'за час', ip, IP_BLOCK, failures)
    except Exception as e:
        db.session.rollback()
        logging.error('Замок на адрес %s не поставился: %s', ip, e)


# ── Учётка насовсем ───────────────────────────────────────────────────────


def blockable(account):
    """Закрывается ли учётка насовсем: только по табельному номеру."""
    return account.login.isdigit()


def should_block(account):
    return (account.blocked_at is None and blockable(account)
            and (account.failed_attempts or 0) >= BLOCK_AFTER)


def unblock(account):
    account.blocked_at = None
    account.failed_attempts = 0
    account.locked_until = None


# ── Ответы ────────────────────────────────────────────────────────────────


def set_outcome(result, seconds=0):
    """Чем кончилась проверка пароля — для ответа маршрута."""
    g.login_outcome = (result, seconds)


def outcome():
    return getattr(g, 'login_outcome', ('wrong', 0))


def login_refusal():
    """Ответ /login на неудачу.

    Коды подобраны под сборки, которые этих ошибок ещё не знают: 429 они
    показывают как «вход временно закрыт» (а с retry_after — «через N
    мин.»), 200 с «Failure» — как «неверный логин или пароль».
    """
    result, seconds = outcome()
    if result == 'locked':
        return jsonify({'message': 'Failure', 'error': 'locked',
                        'retry_after': seconds}), 429
    if result == 'ip_blocked':
        return jsonify({'message': 'Failure', 'error': 'ip_blocked',
                        'retry_after': seconds}), 429
    if result == 'blocked':
        return jsonify({'message': 'Failure', 'error': 'blocked'}), 429
    if result == 'expired':
        return jsonify({'message': 'Failure', 'error': 'code_expired',
                        'days': CODE_LIFETIME_DAYS})
    return jsonify({'message': 'Failure'})


def credentials_refusal():
    """Ответ загрузкам и объявлениям: тексты читает человек у компьютера."""
    result, seconds = outcome()
    minutes = max(1, -(-seconds // 60)) if seconds else 1
    if result == 'locked':
        return jsonify({'message': f'Слишком много неверных попыток. '
                                   f'Попробуйте через {minutes} мин.',
                        'error': 'locked', 'retry_after': seconds}), 429
    if result == 'ip_blocked':
        return jsonify({'message': f'Слишком много неверных паролей с этого '
                                   f'адреса. Попробуйте через {minutes} мин.',
                        'error': 'ip_blocked', 'retry_after': seconds}), 429
    if result == 'blocked':
        return jsonify({'message': 'Учётная запись заблокирована после '
                                   f'{BLOCK_AFTER} неверных паролей подряд. '
                                   'Разблокирует администратор.',
                        'error': 'blocked'}), 429
    if result == 'expired':
        return jsonify({'message': 'Срок временного пароля истёк. '
                                   'Попросите новый код в ОИТиС.',
                        'error': 'code_expired'}), 401
    return jsonify({'message': 'Неверный логин или пароль', 'error': True}), 401


# ── Что видит администратор ───────────────────────────────────────────────


def _failures_since(since):
    """Неудачи с такого-то времени: (сколько, учёток, адресов)."""
    row = (db.session.query(func.count(LoginEvent.id),
                            func.count(func.distinct(LoginEvent.login)),
                            func.count(func.distinct(LoginEvent.ip)))
           .filter(LoginEvent.result.in_(FAILED),
                   LoginEvent.created_at > since).one())
    return int(row[0] or 0), int(row[1] or 0), int(row[2] or 0)


def attack_state():
    failures, accounts, ips = _failures_since(_now() - timedelta(hours=1))
    return {'active': failures >= ATTACK_FAILURES or accounts >= ATTACK_ACCOUNTS,
            'failures': failures, 'accounts': accounts, 'ips': ips}


def _names(employee_ids):
    ids = {e for e in employee_ids if e}
    if not ids:
        return {}
    return dict(db.session.query(Employee.employee_id, Employee.full_name)
                .filter(Employee.employee_id.in_(ids)).all())


def problems(plant_now):
    """Что показать в колокольчике администратора и отправить в Telegram.

    Ключи стабильны, пока беда длится: alerts.py шлёт только перемены, и
    одна атака — один сигнал при начале и один при конце, а не каждые
    пятнадцать минут.
    """
    found = []
    now = _now()
    attack = attack_state()
    if attack['active']:
        found.append({
            'key': 'security_attack',
            'title': 'Похоже на подбор паролей',
            'body': (f'За последний час {attack["failures"]} неверных входов '
                     f'по {attack["accounts"]} учёткам с {attack["ips"]} '
                     'адресов. Подробности — админ-панель → «Безопасность».'),
            'done': 'Подбор паролей прекратился: за последний час неверных '
                    'входов меньше порога.'})

    blocked = (UserAccount.query.filter(UserAccount.blocked_at.isnot(None))
               .order_by(UserAccount.blocked_at).all())
    names = _names(a.employee_id for a in blocked)
    for account in blocked:
        name = names.get(account.employee_id, account.employee_id)
        found.append({
            'key': f'security_blocked:{account.login}',
            'title': f'Учётка {account.login} заблокирована',
            'body': (f'{name}: {account.failed_attempts} неверных паролей '
                     'подряд. Разблокировать — админ-панель → «Безопасность».'),
            'done': f'Учётка {account.login} разблокирована'})

    shift = plant_now - now
    for row in (BlockedIp.query.filter(BlockedIp.blocked_until > now)
                .order_by(BlockedIp.created_at).all()):
        until = (row.blocked_until + shift).strftime('%H:%M')
        found.append({
            'key': f'security_ip:{row.ip}',
            'title': f'Закрыт вход с адреса {row.ip}',
            'body': (f'{row.failures} неверных паролей за час. Откроется в '
                     f'{until} по Семею, раньше — админ-панель → «Безопасность».'),
            'done': f'Вход с адреса {row.ip} снова открыт'})
    return found


def _event_json(e, names):
    return {
        'id': e.id,
        'at': _utc(e.created_at),
        'login': e.login,
        'name': names.get(e.employee_id, '') if e.employee_id else '',
        'ip': e.ip,
        'result': e.result,
        'channel': e.channel,
        'agent': e.agent or '',
    }


def register(app, core):

    @app.route('/api/admin/security', methods=['GET'])
    @core.require_auth
    def admin_security():
        """Вкладка «Безопасность»: кто входит, кто ошибается, что закрыто."""
        if not core._is_admin_account():
            return core._deny()
        now = _now()
        try:
            hours = min(max(int(request.args.get('hours') or 24), 1), 24 * 30)
        except ValueError:
            hours = 24
        try:
            limit = min(max(int(request.args.get('limit') or 200), 1), 500)
        except ValueError:
            limit = 200
        since = now - timedelta(hours=hours)
        kind = request.args.get('result') or 'all'

        ok = LoginEvent.query.filter(LoginEvent.result == 'ok',
                                     LoginEvent.created_at > since).count()
        people = (db.session.query(func.count(func.distinct(LoginEvent.employee_id)))
                  .filter(LoginEvent.result == 'ok',
                          LoginEvent.created_at > since).scalar() or 0)
        failures, failed_accounts, failed_ips = _failures_since(since)

        top = (db.session.query(LoginEvent.ip,
                                func.count(LoginEvent.id),
                                func.count(func.distinct(LoginEvent.login)),
                                func.max(LoginEvent.created_at))
               .filter(LoginEvent.result.in_(FAILED),
                       LoginEvent.created_at > since)
               .group_by(LoginEvent.ip)
               .order_by(func.count(LoginEvent.id).desc())
               .limit(10).all())

        blocked_ips = {r.ip: r for r in BlockedIp.query.filter(
            BlockedIp.blocked_until > now).all()}

        query = LoginEvent.query.filter(LoginEvent.created_at > since)
        if kind == 'failed':
            query = query.filter(LoginEvent.result != 'ok')
        elif kind == 'ok':
            query = query.filter(LoginEvent.result == 'ok')
        events = query.order_by(LoginEvent.id.desc()).limit(limit).all()

        blocked = (UserAccount.query.filter(UserAccount.blocked_at.isnot(None))
                   .order_by(UserAccount.blocked_at.desc()).all())
        locked = (UserAccount.query.filter(UserAccount.blocked_at.is_(None),
                                           UserAccount.locked_until > now)
                  .order_by(UserAccount.locked_until.desc()).all())
        codes = UserAccount.query.filter(
            UserAccount.must_change_password.is_(True),
            UserAccount.is_active.is_(True),
            UserAccount.code_expires_at.isnot(None))
        names = _names([e.employee_id for e in events]
                       + [a.employee_id for a in blocked + locked])

        return jsonify({
            'message': 'Success',
            'hours': hours,
            'rules': {'lock_after': 5, 'block_after': BLOCK_AFTER,
                      'ip_limit': IP_LIMIT,
                      'ip_block_minutes': int(IP_BLOCK.total_seconds() // 60),
                      'code_days': CODE_LIFETIME_DAYS},
            'stats': {'ok': ok, 'people': int(people), 'failed': failures,
                      'failed_accounts': failed_accounts,
                      'failed_ips': failed_ips,
                      'codes_active': codes.filter(
                          UserAccount.code_expires_at > now).count(),
                      'codes_expired': codes.filter(
                          UserAccount.code_expires_at <= now).count()},
            'attack': attack_state(),
            'blocked_accounts': [{
                'login': a.login,
                'name': names.get(a.employee_id, a.employee_id),
                'blocked_at': _utc(a.blocked_at),
                'failed_attempts': a.failed_attempts or 0,
            } for a in blocked],
            'locked_accounts': [{
                'login': a.login,
                'name': names.get(a.employee_id, a.employee_id),
                'seconds': int((a.locked_until - now).total_seconds()) + 1,
                'failed_attempts': a.failed_attempts or 0,
            } for a in locked],
            'blocked_ips': [{
                'ip': r.ip,
                'blocked_at': _utc(r.created_at),
                'blocked_until': _utc(r.blocked_until),
                'failures': r.failures,
                'refused': r.refused,
            } for r in sorted(blocked_ips.values(),
                              key=lambda r: r.created_at, reverse=True)],
            'top_ips': [{
                'ip': ip, 'failures': int(count), 'accounts': int(logins),
                'last_at': _utc(last), 'blocked': ip in blocked_ips,
                'trusted': trusted(ip),
            } for ip, count, logins, last in top],
            'events': [_event_json(e, names) for e in events],
        })

    @app.route('/api/admin/security/accounts/<login>/unblock', methods=['POST'])
    @core.require_auth
    def admin_security_unblock_account(login):
        """Открыть учётку, закрытую после десяти неудач, и снять замок."""
        if not core._is_admin_account():
            return core._deny()
        account = db.session.get(UserAccount, login)
        if account is None:
            return jsonify({'message': 'Failure', 'error': 'not_found'}), 404
        unblock(account)
        db.session.commit()
        viewer = getattr(g, 'employee', None)
        logging.info('Учётка %r разблокирована администратором %s', login,
                     viewer.employee_id if viewer else '?')
        return jsonify({'message': 'Success'})

    @app.route('/api/admin/security/ips/unblock', methods=['POST'])
    @core.require_auth
    def admin_security_unblock_ip():
        """Открыть адрес раньше срока."""
        if not core._is_admin_account():
            return core._deny()
        ip = core._text(core._json_body(), 'ip')
        row = db.session.get(BlockedIp, ip) if ip else None
        if row is None:
            return jsonify({'message': 'Failure', 'error': 'not_found'}), 404
        # Строку не удаляем: по её сроку after_failure считает ошибки
        # заново, с этой минуты.
        row.blocked_until = _now()
        db.session.commit()
        logging.info('Адрес %s открыт администратором', ip)
        return jsonify({'message': 'Success'})
