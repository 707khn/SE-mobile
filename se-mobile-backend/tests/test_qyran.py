"""Qyran AI: тревоги от модели, телефоны Qyran и пуши по участкам."""

from types import SimpleNamespace

import pytest

pytest.importorskip('firebase_admin')

import app as app_module  # noqa: E402
from firebase_admin import messaging as fb_messaging  # noqa: E402
from models import db, FcmToken  # noqa: E402
from qyran import QyranAlert, QyranDevice  # noqa: E402

_CHIEF = '0000000631'       # главный энергетик — начальник по должности
_MECHANIC = '0000000137'    # рядовой; пускаем через QYRAN_USERS
_KEY = 'qyran-test-secret'


@pytest.fixture(autouse=True)
def clean(app, monkeypatch):
    monkeypatch.setenv('QYRAN_SECRET', _KEY)
    monkeypatch.delenv('QYRAN_USERS', raising=False)
    yield
    with app.app_context():
        QyranAlert.query.delete()
        QyranDevice.query.delete()
        FcmToken.query.filter(FcmToken.token.like('qy-%')).delete(
            synchronize_session=False)
        db.session.commit()


@pytest.fixture
def firebase(monkeypatch):
    sent = []
    answers = {}

    def _send(message, dry_run=False, app=None):
        sent.append(message)
        return SimpleNamespace(responses=[
            SimpleNamespace(success=answers.get(t) is None,
                            exception=answers.get(t))
            for t in message.tokens])

    monkeypatch.setattr(app_module, '_get_firebase', lambda: object())
    monkeypatch.setattr(fb_messaging, 'send_each_for_multicast', _send)
    return SimpleNamespace(sent=sent, answers=answers)


def _auth(app, employee_id):
    with app.app_context():
        return {'Authorization': 'Bearer ' + app_module._issue_token(employee_id)}


def _alert(key='A0178-2030-03-04', section='Комплектовка', **extra):
    return {'key': key, 'asset_id': 'A0178', 'section': section,
            'asset_name': 'Двигатель конвейера №3', 'level': 'high',
            'risk': 0.83, 'title': 'Риск отказа: Двигатель конвейера №3',
            'details': 'Вибрация растёт третий день', **extra}


def _post(client, alerts, key=_KEY):
    return client.post('/api/qyran/alerts', headers={'X-Qyran-Key': key},
                       json={'alerts': alerts})


def test_model_needs_the_secret(client, monkeypatch):
    assert _post(client, [_alert()], key='wrong').status_code == 403
    assert _post(client, [_alert()], key='').status_code == 403
    monkeypatch.setenv('QYRAN_SECRET', '')
    # Пустой секрет — «не настроено», а не «пускать всех».
    assert _post(client, [_alert()], key='').status_code == 403


def test_who_may_use_qyran(app, client, monkeypatch):
    assert client.get('/api/qyran/alerts').status_code == 401
    assert client.get('/api/qyran/alerts',
                      headers=_auth(app, _MECHANIC)).status_code == 403
    assert client.get('/api/qyran/alerts',
                      headers=_auth(app, _CHIEF)).status_code == 200
    monkeypatch.setenv('QYRAN_USERS', '137')     # без ведущих нулей тоже
    me = client.get('/api/qyran/me', headers=_auth(app, _MECHANIC)).get_json()
    assert me['allowed'] is True


def test_alert_is_pushed_once_by_section(app, client, firebase):
    h = _auth(app, _CHIEF)
    assert client.post('/api/qyran/device', headers=h, json={
        'token': 'qy-all'}).status_code == 200
    assert client.post('/api/qyran/device', headers=h, json={
        'token': 'qy-paint', 'sections': ['Малярная']}).status_code == 200

    r = _post(client, [_alert(), _alert()]).get_json()
    assert (r['new'], r['skipped'], r['delivered']) == (1, 1, 1)
    msg, = firebase.sent
    assert msg.tokens == ['qy-all']
    assert msg.android.notification.channel_id == 'pm_alerts'
    assert msg.notification.title == 'Qyran AI · Комплектовка'
    # Подробности остаются на сервере и в Google не уходят.
    assert 'Вибрация' not in msg.notification.body
    assert msg.data['type'] == 'qyran'

    # Та же тревога на следующем прогоне модели — не повтор.
    assert _post(client, [_alert()]).get_json()['new'] == 0
    assert len(firebase.sent) == 1

    _post(client, [_alert(key='B1', section='Малярная')])
    assert sorted(firebase.sent[-1].tokens) == ['qy-all', 'qy-paint']

    alerts = client.get('/api/qyran/alerts', headers=h).get_json()['alerts']
    assert [a['key'] for a in alerts] == ['B1', 'A0178-2030-03-04']
    assert alerts[1]['details'] == 'Вибрация растёт третий день'
    newer = client.get(f'/api/qyran/alerts?after={alerts[1]["id"]}',
                       headers=h).get_json()['alerts']
    assert [a['key'] for a in newer] == ['B1']


def test_qyran_phones_do_not_get_se_mobile_pushes(app, client, firebase):
    """Телефон Qyran — в своей таблице: расчётный листок туда не уйдёт."""
    client.post('/api/qyran/device', headers=_auth(app, _CHIEF),
                json={'token': 'qy-phone'})
    with app.app_context():
        app_module._push_to([_CHIEF], 'Зарплата', 'Готов', {'type': 'payslip'})
    assert all('qy-phone' not in m.tokens for m in firebase.sent)


def test_dead_qyran_phone_is_dropped(app, client, firebase):
    client.post('/api/qyran/device', headers=_auth(app, _CHIEF),
                json={'token': 'qy-gone'})
    firebase.answers['qy-gone'] = fb_messaging.UnregisteredError('удалено')
    _post(client, [_alert()])
    with app.app_context():
        assert QyranDevice.query.filter_by(token='qy-gone').count() == 0


def test_bad_input_is_skipped_not_500(client):
    r = _post(client, [None, 'x', {'key': 'k'}, _alert(level='weird', risk='9')])
    body = r.get_json()
    assert r.status_code == 200 and (body['new'], body['skipped']) == (1, 3)
    assert client.post('/api/qyran/alerts', headers={'X-Qyran-Key': _KEY},
                       json={'alerts': 'nope'}).status_code == 400


def test_without_firebase_alerts_are_still_kept(app, client, monkeypatch):
    monkeypatch.setattr(app_module, '_get_firebase', lambda: None)
    assert _post(client, [_alert()]).get_json()['new'] == 1
    with app.app_context():
        assert QyranAlert.query.count() == 1
