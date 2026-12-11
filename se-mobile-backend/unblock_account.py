"""Открыть учётку или адрес с сервера — когда в админ-панель не войти.

Учётка закрывается насовсем после десяти неверных паролей подряд
(login_guard.py), и обычно её открывает администратор во вкладке
«Безопасность». Но если закрыта учётка самого администратора, а
вошедшего телефона под рукой нет, открыть её можно только здесь.

Запуск на сервере — одной строкой, без кавычек:

    sudo /opt/se-mobile/venv/bin/python /opt/se-mobile/se-mobile-backend/unblock_account.py 450

Без номера — покажет, что сейчас закрыто, и ничего не изменит. Номер
учётки — откроет её и снимет замок. Адрес вида 1.2.3.4 — откроет вход с
этого адреса.
"""

import argparse
import ipaddress
import os
import sys

_BACKEND = '/opt/se-mobile/se-mobile-backend'
_ENV_FILE = '/etc/se-mobile.env'


def _server_settings():
    """Настройки службы — сами, чтобы команда обходилась без кавычек."""
    if os.path.exists(_ENV_FILE):
        with open(_ENV_FILE, encoding='utf-8') as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith('#') or '=' not in line:
                    continue
                key, value = line.split('=', 1)
                key = key.strip()
                if key.startswith('export '):
                    key = key[len('export '):].strip()
                value = value.strip()
                if len(value) >= 2 and value[0] == value[-1] and value[0] in '"\'':
                    value = value[1:-1]
                os.environ.setdefault(key, value)
    if os.path.isdir(_BACKEND):
        os.chdir(_BACKEND)
        if _BACKEND not in sys.path:
            sys.path.insert(0, _BACKEND)


def _is_ip(value):
    try:
        ipaddress.ip_address(value)
        return True
    except ValueError:
        return False


def run(target, out=print):
    """Открыть учётку или адрес; без target — показать закрытое."""
    from datetime import datetime
    import login_guard
    from models import db, BlockedIp, UserAccount

    now = datetime.utcnow()
    if not target:
        blocked = UserAccount.query.filter(
            UserAccount.blocked_at.isnot(None)).order_by(UserAccount.login).all()
        ips = BlockedIp.query.filter(BlockedIp.blocked_until > now).all()
        if not blocked and not ips:
            out('Закрытых учёток и адресов нет.')
        for account in blocked:
            out(f'учётка {account.login}: закрыта {account.blocked_at:%d.%m.%Y %H:%M} UTC, '
                f'{account.failed_attempts} неудач подряд')
        for row in ips:
            out(f'адрес {row.ip}: закрыт до {row.blocked_until:%H:%M} UTC')
        return 0

    if _is_ip(target):
        row = db.session.get(BlockedIp, target)
        if row is None or row.blocked_until <= now:
            out(f'Адрес {target} не закрыт.')
            return 0
        row.blocked_until = now
        db.session.commit()
        out(f'Адрес {target} открыт.')
        return 0

    account = db.session.get(UserAccount, target)
    if account is None:
        out(f'Учётки {target} нет.')
        return 1
    login_guard.unblock(account)
    db.session.commit()
    out(f'Учётка {target} открыта, замок снят.')
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('target', nargs='?', default='',
                        help='логин учётки или адрес; пусто — показать закрытое')
    args = parser.parse_args()
    _server_settings()
    import app as app_module
    application = app_module.create_app()
    with application.app_context():
        return run(args.target.strip())


if __name__ == '__main__':
    sys.exit(main())
