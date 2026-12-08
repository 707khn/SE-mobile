"""Qyran AI: тревоги по оборудованию — пушем в приложение Qyran AI.

Qyran AI — отдельное приложение: модель предсказывает отказ двигателей,
насосов, вентиляторов и редукторов по участкам. Своего сервера у него нет,
поэтому тревоги и уведомления идут через этот: здесь уже есть ключ Firebase,
вход сотрудников и журнал рассылок.

Как это устроено:

* Модель (скрипт по расписанию) шлёт тревоги на POST /api/qyran/alerts с
  ключом QYRAN_SECRET в заголовке X-Qyran-Key — как турникет. Повтор той же
  тревоги (тот же key) второй раз не рассылается.
* Приложение Qyran входит тем же /login, что и SE-mobile, и привязывает свой
  телефон на POST /api/qyran/device — с участками, по которым человек хочет
  получать тревоги.
* Телефоны Qyran лежат в своей таблице, а не в fcm_tokens. Иначе расчётные
  листки и меню столовой приходили бы в Qyran, а тревоги — в SE-mobile.

Пользоваться Qyran могут сотрудники из QYRAN_USERS (табельные через запятую)
начальники по должности и администратор системы; механиков участков
вписывают в QYRAN_USERS.

В пуше — только повод («Комплектовка: риск отказа»), он проходит через
Google. Вероятность, признаки и прочие подробности — в GET /api/qyran/alerts,
на нашем сервере.
"""

import hmac
import logging
import os
from datetime import datetime, timedelta

from flask import g, jsonify, request

from models import db

# Канал уведомлений на телефоне — тот же, что создаёт приложение Qyran
# (apps/android/.../MainActivity.java, CHANNEL).
CHANNEL = 'pm_alerts'
LEVELS = ('high', 'medium')
_KEEP = timedelta(days=90)
_SHOW = timedelta(days=30)
_MAX_BATCH = 500
_PUSH_BATCH = 450


class QyranAlert(db.Model):
    __tablename__ = 'qyran_alerts'
    id = db.Column(db.Integer, primary_key=True)
    # Ключ от модели: оборудование + день + повод. По нему отсекаем повторы.
    key = db.Column(db.String(120), nullable=False, unique=True)
    asset_id = db.Column(db.String(40), nullable=False)
    asset_name = db.Column(db.String(200))
    section = db.Column(db.String(60), nullable=False, default='')
    level = db.Column(db.String(10), nullable=False, default='high')
    risk = db.Column(db.Float)
    title = db.Column(db.String(200), nullable=False)
    # Подробности — только здесь, в пуш не уходят.
    details = db.Column(db.Text)
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow,
                           index=True)
    devices = db.Column(db.Integer, nullable=False, default=0)
    delivered = db.Column(db.Integer, nullable=False, default=0)


class QyranDevice(db.Model):
    __tablename__ = 'qyran_devices'
    id = db.Column(db.Integer, primary_key=True)
    employee_id = db.Column(db.String(10), db.ForeignKey('employees.employee_id'),
                            nullable=False)
    token = db.Column(db.String(512), nullable=False, unique=True)
    # Участки через «|»; пусто — все участки.
    sections = db.Column(db.Text, nullable=False, default='')
    created_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow)


def _env_ids(name):
    ids = set()
    for part in os.environ.get(name, '').split(','):
        part = part.strip()
        if part:
            ids.add(part)
            ids.add(part.lstrip('0') or '0')
    return ids


def may_use(employee, core):
    """Пускать ли в Qyran: список QYRAN_USERS, начальник или администратор."""
    if employee is None:
        return False
    eid = str(employee.employee_id)
    allowed = _env_ids('QYRAN_USERS')
    if eid in allowed or (eid.lstrip('0') or '0') in allowed:
        return True
    return bool(core._is_manager_employee(employee)
                or core._is_system_admin(employee.job_title))


def _sections_of(device):
    return [s for s in (device.sections or '').split('|') if s]


def _wants(device, section):
    secs = _sections_of(device)
    return not secs or section in secs


def _short(text, n):
    text = (text or '').strip()
    return text if len(text) <= n else text[:n - 1] + '…'


def push_alert(alert, core):
    """Шлёт тревогу на телефоны Qyran. Возвращает (устройств, доставлено)."""
    devices = [d for d in QyranDevice.query.all() if _wants(d, alert.section)]
    if not devices:
        return 0, 0
    if not core._get_firebase():
        logging.info('Qyran: тревога %s не разослана — Firebase не настроен',
                     alert.key)
        return len(devices), 0
    fb = core.fb_messaging
    tokens = [d.token for d in devices]
    title = _short(f'Qyran AI · {alert.section}' if alert.section else 'Qyran AI', 60)
    body = _short(alert.title, 120)
    data = {'type': 'qyran', 'alert_id': str(alert.id),
            'asset_id': alert.asset_id, 'level': alert.level}
    sent = 0
    dead = set()
    for start in range(0, len(tokens), _PUSH_BATCH):
        chunk = tokens[start:start + _PUSH_BATCH]
        message = fb.MulticastMessage(
            tokens=chunk,
            notification=fb.Notification(title=title, body=body),
            data=data,
            android=fb.AndroidConfig(
                priority='high',
                notification=fb.AndroidNotification(channel_id=CHANNEL)),
        )
        try:
            response = fb.send_each_for_multicast(message)
        except Exception as e:
            logging.warning('Qyran: тревога %s не ушла: %s', alert.key, e)
            continue
        for index, result in enumerate(response.responses):
            if result.success:
                sent += 1
            elif isinstance(result.exception, (fb.UnregisteredError,
                                               fb.SenderIdMismatchError)):
                dead.add(chunk[index])
    if dead:
        QyranDevice.query.filter(QyranDevice.token.in_(dead)).delete(
            synchronize_session=False)
    people = sorted({d.employee_id for d in devices})
    try:
        core._log_push(data, title, body, people, audience='person',
                       source='auto', status='sent' if sent else 'error',
                       devices=len(tokens), delivered=sent,
                       failed=len(tokens) - sent)
    except Exception as e:      # журнал не повод терять тревогу
        db.session.rollback()
        logging.warning('Qyran: журнал не записан: %s', e)
    return len(tokens), sent


def _alert_json(a):
    return {
        'id': a.id, 'key': a.key, 'asset_id': a.asset_id,
        'asset_name': a.asset_name or '', 'section': a.section or '',
        'level': a.level, 'risk': a.risk, 'title': a.title,
        'details': a.details or '',
        'created_at': a.created_at.strftime('%Y-%m-%dT%H:%M:%SZ'),
    }


def register(app, core):

    def _fail(error, status):
        return jsonify({'message': 'Failure', 'error': error}), status

    def _viewer():
        """Сотрудник с пропуском и правом на Qyran — или ответ-отказ."""
        viewer = getattr(g, 'employee', None)
        if viewer is None:
            return None, _fail('unauthorized', 401)
        if not may_use(viewer, core):
            return None, _fail('forbidden', 403)
        return viewer, None

    @app.route('/api/qyran/alerts', methods=['POST'])
    def qyran_post_alerts():
        """Тревоги от модели. Ключ — в заголовке X-Qyran-Key."""
        expected = os.environ.get('QYRAN_SECRET', '')
        given = request.headers.get('X-Qyran-Key', '')
        # Пустой секрет — «забыли настроить», а не «пускать всех».
        if not expected or not hmac.compare_digest(given.encode(),
                                                   expected.encode()):
            if not expected:
                logging.error('QYRAN_SECRET не задан — тревоги Qyran не принимаются')
            return _fail('forbidden', 403)
        data = core._json_body()
        items = data.get('alerts')
        if not isinstance(items, list) or len(items) > _MAX_BATCH:
            return _fail('alerts must be a list (max %d)' % _MAX_BATCH, 400)
        new = []
        skipped = 0
        for item in items:
            if not isinstance(item, dict):
                skipped += 1
                continue
            key = core._text(item, 'key')[:120]
            asset_id = core._text(item, 'asset_id')[:40]
            title = core._text(item, 'title')[:200]
            if not key or not asset_id or not title:
                skipped += 1
                continue
            if QyranAlert.query.filter_by(key=key).first() or \
                    any(a.key == key for a in new):
                skipped += 1
                continue
            level = core._text(item, 'level')
            risk = item.get('risk')
            alert = QyranAlert(
                key=key, asset_id=asset_id,
                asset_name=core._text(item, 'asset_name')[:200] or None,
                section=core._text(item, 'section')[:60],
                level=level if level in LEVELS else 'high',
                risk=float(risk) if isinstance(risk, (int, float)) and
                not isinstance(risk, bool) else None,
                title=title,
                details=core._text(item, 'details')[:4000] or None)
            db.session.add(alert)
            new.append(alert)
        db.session.commit()
        delivered = 0
        for alert in new:
            alert.devices, alert.delivered = push_alert(alert, core)
            delivered += alert.delivered
        QyranAlert.query.filter(
            QyranAlert.created_at < datetime.utcnow() - _KEEP
        ).delete(synchronize_session=False)
        db.session.commit()
        return jsonify({'message': 'Success', 'new': len(new),
                        'skipped': skipped, 'delivered': delivered})

    @app.route('/api/qyran/alerts', methods=['GET'])
    @core.require_auth
    def qyran_get_alerts():
        """Тревоги за 30 дней, новые сверху; ?after=<id> — только новее."""
        viewer, refused = _viewer()
        if refused:
            return refused
        q = QyranAlert.query.filter(
            QyranAlert.created_at >= datetime.utcnow() - _SHOW)
        after = request.args.get('after', '')
        if after.isdigit():
            q = q.filter(QyranAlert.id > int(after))
        rows = q.order_by(QyranAlert.id.desc()).limit(300).all()
        return jsonify({'message': 'Success',
                        'alerts': [_alert_json(a) for a in rows]})

    @app.route('/api/qyran/me', methods=['GET'])
    @core.require_auth
    def qyran_me():
        """Можно ли в Qyran и включены ли пуши на сервере."""
        viewer = getattr(g, 'employee', None)
        if viewer is None:
            return _fail('unauthorized', 401)
        state = core._push_state()
        return jsonify({'message': 'Success',
                        'allowed': may_use(viewer, core),
                        'full_name': viewer.full_name,
                        'push': bool(state.get('enabled')),
                        'push_problem': state.get('problem')})

    @app.route('/api/qyran/device', methods=['POST'])
    @core.require_auth
    def qyran_device():
        """Привязать телефон Qyran к вошедшему; sections — список участков."""
        viewer, refused = _viewer()
        if refused:
            return refused
        data = core._json_body()
        token = core._text(data, 'token')
        if not token or len(token) > 512:
            return _fail('token required', 400)
        secs = data.get('sections')
        secs = [str(s).strip().replace('|', ' ')[:60] for s in secs
                if str(s).strip()] if isinstance(secs, list) else []
        row = QyranDevice.query.filter_by(token=token).first()
        if row is None:
            row = QyranDevice(token=token)
            db.session.add(row)
        row.employee_id = viewer.employee_id
        row.sections = '|'.join(secs[:50])
        db.session.commit()
        return jsonify({'message': 'Success'})

    @app.route('/api/qyran/device', methods=['DELETE'])
    @core.require_auth
    def qyran_device_delete():
        viewer = getattr(g, 'employee', None)
        if viewer is None:
            return _fail('unauthorized', 401)
        token = core._text(core._json_body(), 'token')
        if not token:
            return _fail('token required', 400)
        QyranDevice.query.filter_by(token=token,
                                    employee_id=viewer.employee_id).delete()
        db.session.commit()
        return jsonify({'message': 'Success'})
