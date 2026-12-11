"""Защита входа от подбора (login_guard.py).

Замок на учётке был, но подбор «вширь» — по одному паролю на каждой из
пятисот учёток — в него почти не упирался, выданный код из ОИТиС жил
бессрочно, а узнать о подборе было не из чего. Здесь — что теперь:
неделя жизни коду, учётка закрывается после десяти неудач подряд, адрес —
после двадцати неверных паролей за час, всё ложится в журнал и доходит до
администратора.
"""

import os
from datetime import datetime, timedelta

import pytest
from werkzeug.security import generate_password_hash

import alerts
import app as app_module
import login_guard
from models import (db, BlockedIp, Employee, LoginEvent, UserAccount,
                    CODE_LIFETIME_DAYS)

_ID = 'GRD00001'
_LOGIN = '97001'
_PASSWORD = 'зелёный-трамвай-42'
_CODE_ID = 'GRD00002'
_CODE_LOGIN = '97002'
_CODE = '58213'
_NAMED_ID = 'GRD00003'
_NAMED = 'grd-named'
_TEST_IPS = [f'203.0.113.{n}' for n in range(1, 30)]


@pytest.fixture
def accounts(app, remove_employee):
    with app.app_context():
        for employee_id, login, password, temporary in (
                (_ID, _LOGIN, _PASSWORD, False),
                (_CODE_ID, _CODE_LOGIN, _CODE, True),
                (_NAMED_ID, _NAMED, _PASSWORD, False)):
            remove_employee(employee_id)
            UserAccount.query.filter_by(login=login).delete()
            db.session.add(Employee(employee_id=employee_id,
                                    full_name=f'Проверка {login}',
                                    job_title='Инженер'))
            db.session.add(UserAccount(
                login=login, employee_id=employee_id,
                password_hash=generate_password_hash(password),
                must_change_password=temporary))
        db.session.commit()
    yield
    with app.app_context():
        LoginEvent.query.filter(LoginEvent.ip.in_(_TEST_IPS)).delete(
            synchronize_session=False)
        LoginEvent.query.filter(LoginEvent.login.in_(
            [_LOGIN, _CODE_LOGIN, _NAMED])).delete(synchronize_session=False)
        LoginEvent.query.filter(LoginEvent.login.like('nobody-%')).delete(
            synchronize_session=False)
        BlockedIp.query.filter(BlockedIp.ip.in_(_TEST_IPS)).delete(
            synchronize_session=False)
        for login in (_LOGIN, _CODE_LOGIN, _NAMED):
            UserAccount.query.filter_by(login=login).delete()
        db.session.commit()


@pytest.fixture
def admin_headers(app):
    with app.app_context():
        admin = app_module._authenticate('admin', os.environ['ADMIN_PASSWORD'])
        token = app_module._issue_token(admin)
    return {'Authorization': f'Bearer {token}'}


def _login(client, login, password, ip='203.0.113.1'):
    return client.post('/login', json={'login': login, 'password': password},
                       headers={'X-Real-IP': ip})


def _account(login):
    return db.session.get(UserAccount, login)


def _unlock(app, login):
    """Как будто замок отпер себя сам: прошло время."""
    with app.app_context():
        _account(login).locked_until = None
        db.session.commit()


# ── Срок выданного кода ───────────────────────────────────────────────────


def test_issued_code_lives_a_week(app, accounts):
    with app.app_context():
        expires = _account(_CODE_LOGIN).code_expires_at
        assert expires is not None
        left = expires - datetime.utcnow()
        assert timedelta(days=CODE_LIFETIME_DAYS - 1) < left \
            <= timedelta(days=CODE_LIFETIME_DAYS)
        # Свой пароль — без срока.
        assert _account(_LOGIN).code_expires_at is None


def test_code_works_within_the_week(client, accounts):
    answer = _login(client, _CODE_LOGIN, _CODE).get_json()
    assert answer['message'] == 'Success'
    assert answer['must_change_password'] is True


def test_expired_code_is_refused_and_says_so(app, client, accounts):
    with app.app_context():
        _account(_CODE_LOGIN).code_expires_at = datetime.utcnow() - timedelta(
            minutes=1)
        db.session.commit()
    answer = _login(client, _CODE_LOGIN, _CODE)
    assert answer.status_code == 200
    assert answer.get_json()['error'] == 'code_expired'
    assert 'token' not in answer.get_json()
    # Неверный код у истёкшего — просто неверный: подборщику «срок истёк» не
    # подсказывает, что код он угадал.
    wrong = _login(client, _CODE_LOGIN, '11111').get_json()
    assert wrong == {'message': 'Failure'}
    with app.app_context():
        # Верный, но истёкший код неудачей не считается.
        assert _account(_CODE_LOGIN).failed_attempts == 1
        kinds = [e.result for e in LoginEvent.query.filter_by(
            login=_CODE_LOGIN).order_by(LoginEvent.id)]
        assert kinds == ['expired', 'wrong']


def test_own_password_drops_the_deadline_and_reset_starts_it_again(
        app, client, accounts):
    token = _login(client, _CODE_LOGIN, _CODE).get_json()['token']
    changed = client.post('/change-password', json={
        'old_password': _CODE, 'new_password': 'кот-в-сапогах-19'},
        headers={'Authorization': f'Bearer {token}'})
    assert changed.status_code == 200
    with app.app_context():
        account = _account(_CODE_LOGIN)
        assert account.must_change_password is False
        assert account.code_expires_at is None
        app_module.reset_password(account, generate_password_hash('77777'))
        db.session.commit()
        assert _account(_CODE_LOGIN).code_expires_at > datetime.utcnow() + \
            timedelta(days=CODE_LIFETIME_DAYS - 1)


def test_codes_issued_before_get_a_week_from_now(app, accounts):
    with app.app_context():
        UserAccount.query.filter_by(login=_CODE_LOGIN).update(
            {UserAccount.code_expires_at: None}, synchronize_session=False)
        db.session.commit()
        app_module._start_code_clock()
        db.session.expire_all()
        assert _account(_CODE_LOGIN).code_expires_at > datetime.utcnow() + \
            timedelta(days=CODE_LIFETIME_DAYS - 1)
        assert _account(_LOGIN).code_expires_at is None


def test_admin_reset_tells_until_when(client, accounts, admin_headers):
    answer = client.post(f'/api/admin/accounts/{_LOGIN}/reset',
                         headers=admin_headers).get_json()
    assert answer['days'] == CODE_LIFETIME_DAYS
    assert answer['expires_at']


# ── Учётка насовсем после десяти неудач ───────────────────────────────────


def _fail_times(app, client, login, times, ip='203.0.113.2'):
    last = None
    for _ in range(times):
        _unlock(app, login)
        last = _login(client, login, 'не-тот-пароль', ip)
    return last


def test_ten_failures_in_a_row_block_the_account(app, client, accounts):
    ninth = _fail_times(app, client, _LOGIN, 9)
    assert ninth.get_json()['error'] == 'locked'
    with app.app_context():
        assert _account(_LOGIN).blocked_at is None
    tenth = _fail_times(app, client, _LOGIN, 1)
    assert tenth.status_code == 429
    assert tenth.get_json()['error'] == 'blocked'
    with app.app_context():
        assert _account(_LOGIN).blocked_at is not None
    # Замок истёк — а верный пароль всё равно не пускает: открыть может
    # только администратор.
    _unlock(app, _LOGIN)
    right = _login(client, _LOGIN, _PASSWORD)
    assert right.status_code == 429 and right.get_json()['error'] == 'blocked'


def test_admin_unblocks(app, client, accounts, admin_headers):
    _fail_times(app, client, _LOGIN, 10)
    page = client.get('/api/admin/security', headers=admin_headers).get_json()
    assert _LOGIN in {a['login'] for a in page['blocked_accounts']}
    done = client.post(f'/api/admin/security/accounts/{_LOGIN}/unblock',
                       headers=admin_headers)
    assert done.status_code == 200
    assert _login(client, _LOGIN, _PASSWORD).get_json()['message'] == 'Success'


def test_password_reset_unblocks(app, client, accounts):
    _fail_times(app, client, _LOGIN, 10)
    with app.app_context():
        app_module.reset_password(_account(_LOGIN),
                                  generate_password_hash('64028'))
        db.session.commit()
    assert _login(client, _LOGIN, '64028').get_json()['message'] == 'Success'


def test_named_accounts_are_not_blocked_forever(app, client, accounts):
    _fail_times(app, client, _NAMED, 12)
    with app.app_context():
        assert _account(_NAMED).blocked_at is None
    _unlock(app, _NAMED)
    assert _login(client, _NAMED, _PASSWORD).get_json()['message'] == 'Success'


def test_uploads_say_the_account_is_blocked(app, client, accounts):
    _fail_times(app, client, _LOGIN, 10)
    answer = client.post('/api/news/announcements', json={
        'login': _LOGIN, 'password': _PASSWORD, 'title': 'Проверка'},
        headers={'X-Real-IP': '203.0.113.3'})
    assert answer.status_code == 429
    assert answer.get_json()['error'] == 'blocked'
    assert 'заблокирована' in answer.get_json()['message']


def test_blocked_account_reaches_the_admin(app, client, accounts):
    _fail_times(app, client, _LOGIN, 10)
    with app.app_context():
        keys = {p['key']: p for p in app_module._system_problems()}
    item = keys[f'security_blocked:{_LOGIN}']
    assert 'разблокирована' in item['done']


# ── Адрес ─────────────────────────────────────────────────────────────────


def test_twenty_wrong_passwords_close_the_address(app, client, accounts,
                                                   admin_headers):
    ip = '203.0.113.9'
    # Вширь: по одному паролю на разные логины, ни один замок не сработал.
    for n in range(login_guard.IP_LIMIT):
        _login(client, f'nobody-{n}', 'qwerty123', ip)
    answer = _login(client, _LOGIN, _PASSWORD, ip)
    assert answer.status_code == 429
    body = answer.get_json()
    assert body['error'] == 'ip_blocked' and body['retry_after'] > 3000
    # С другого адреса тот же человек входит.
    assert _login(client, _LOGIN, _PASSWORD, '203.0.113.10').get_json()[
        'message'] == 'Success'
    with app.app_context():
        row = db.session.get(BlockedIp, ip)
        assert row.failures == login_guard.IP_LIMIT and row.refused == 1
        keys = {p['key'] for p in app_module._system_problems()}
        assert f'security_ip:{ip}' in keys
    page = client.get('/api/admin/security', headers=admin_headers).get_json()
    assert ip in {r['ip'] for r in page['blocked_ips']}
    assert ip in {r['ip'] for r in page['top_ips']}

    # Администратор открыл — и первая же ошибка не закрывает снова.
    assert client.post('/api/admin/security/ips/unblock', json={'ip': ip},
                       headers=admin_headers).status_code == 200
    _login(client, 'nobody-again', 'qwerty123', ip)
    assert _login(client, _LOGIN, _PASSWORD, ip).get_json()[
        'message'] == 'Success'


def test_lock_on_one_account_does_not_close_the_address(app, client, accounts):
    """Человек жмёт «Войти» в запертую учётку — адрес от этого не закрыт."""
    ip = '203.0.113.11'
    _fail_times(app, client, _LOGIN, 5, ip)
    for _ in range(30):
        assert _login(client, _LOGIN, 'не-тот', ip).get_json()['error'] == 'locked'
    with app.app_context():
        assert db.session.get(BlockedIp, ip) is None


def test_trusted_address_is_never_closed(client, accounts, monkeypatch):
    monkeypatch.setenv('LOGIN_TRUSTED_IPS', '203.0.113.0/28')
    ip = '203.0.113.12'
    for n in range(login_guard.IP_LIMIT + 5):
        _login(client, f'nobody-{n}', 'qwerty123', ip)
    assert _login(client, _LOGIN, _PASSWORD, ip).get_json()[
        'message'] == 'Success'


def test_address_header_is_trusted_only_from_nginx(app, client, accounts):
    """X-Real-IP верим только от самого сервера: снаружи его подделают."""
    client.post('/login', json={'login': _LOGIN, 'password': 'x'},
                headers={'X-Real-IP': '203.0.113.13'},
                environ_base={'REMOTE_ADDR': '198.51.100.7'})
    with app.app_context():
        last = LoginEvent.query.filter_by(login=_LOGIN).order_by(
            LoginEvent.id.desc()).first()
        assert last.ip == '198.51.100.7'
        LoginEvent.query.filter_by(ip='198.51.100.7').delete()
        db.session.commit()


# ── Журнал и вкладка ──────────────────────────────────────────────────────


def test_every_attempt_lands_in_the_journal(app, client, accounts,
                                            admin_headers):
    _login(client, _LOGIN, 'не-тот', '203.0.113.14')
    _login(client, _LOGIN, _PASSWORD, '203.0.113.14')
    _login(client, 'nobody-x', 'qwerty123', '203.0.113.14')
    page = client.get('/api/admin/security', headers=admin_headers).get_json()
    mine = [e for e in page['events'] if e['ip'] == '203.0.113.14']
    assert [e['result'] for e in mine] == ['unknown', 'ok', 'wrong']
    assert mine[1]['name'] == f'Проверка {_LOGIN}'
    assert page['stats']['ok'] >= 1 and page['stats']['failed'] >= 2
    failed = client.get('/api/admin/security?result=failed',
                        headers=admin_headers).get_json()['events']
    assert all(e['result'] != 'ok' for e in failed)


def test_security_tab_is_for_the_admin_only(app, client, accounts):
    token = _login(client, _LOGIN, _PASSWORD).get_json()['token']
    h = {'Authorization': f'Bearer {token}'}
    assert client.get('/api/admin/security', headers=h).status_code == 403
    assert client.post(f'/api/admin/security/accounts/{_LOGIN}/unblock',
                       headers=h).status_code == 403
    assert client.post('/api/admin/security/ips/unblock', json={'ip': '1.2.3.4'},
                       headers=h).status_code == 403
    assert client.get('/api/admin/security').status_code in (401, 403)


def test_mass_failures_look_like_an_attack(app, client, accounts):
    for n in range(login_guard.ATTACK_ACCOUNTS):
        _login(client, f'nobody-{n}', 'qwerty123', _TEST_IPS[15 + n % 10])
    with app.app_context():
        found = {p['key']: p for p in app_module._system_problems()}
    assert 'security_attack' in found
    assert found['security_attack']['done']


# ── Сигнал в Telegram ─────────────────────────────────────────────────────


def test_alert_says_its_own_words_when_over():
    before = {'security_blocked:450': {
        'title': 'Учётка 450 заблокирована', 'body': '…',
        'done': 'Учётка 450 разблокирована'}}
    assert alerts.changes(before, {}) == ['✅ Учётка 450 разблокирована']


def test_alerts_go_in_one_message():
    said = [f'⚠️ Учётка {n} заблокирована' for n in range(40)]
    messages = alerts.batch(said)
    assert len(messages) == 1
    assert all(f'Учётка {n} ' in messages[0] for n in range(40))
    assert alerts.batch([]) == []
