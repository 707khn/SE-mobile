"""Сигналы администратору: что сломалось и что починилось — в Telegram.

Всё, о чём здесь сигналим, приложение и так видит (_system_problems): копии
базы, их вывоз и пробное восстановление, сборки из GitHub, сторож, выкладка,
свежесть проходов и листков. Но видно это было только на экране
«Обновление», то есть почти никогда. Скрипт запускает таймер
se-mobile-alerts (deploy/install-autodeploy.sh), сравнивает список с прошлым
разом и шлёт только перемены: новая беда — один раз, починилось — один раз.

Отправляет deploy/notify.sh — настройки в /etc/se-mobile-alerts.env.
"""

import json
import os
import subprocess
import sys

STATE = os.environ.get('ALERTS_STATE', '/var/lib/se-mobile/alerts/sent.json')
NOTIFY = os.environ.get(
    'NOTIFY', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..',
                           'deploy', 'notify.sh'))


def changes(before, now):
    """Что сказать: [(текст)] — новые и починенные, по ключу.

    У сигнала может быть своё «done» — что сказать, когда беда кончилась:
    «Учётка 450 разблокирована» вместо «Исправлено: учётка 450
    заблокирована».
    """
    said = []
    for key, item in now.items():
        if key not in before:
            said.append(f'⚠️ {item["title"]}. {item["body"]}'.strip())
    for key, item in before.items():
        if key not in now:
            done = item.get('done')
            said.append(f'✅ {done}' if done else f'✅ Исправлено: {item["title"]}')
    return said


# Telegram берёт до 4096 знаков в сообщении; с запасом на подпись сервера.
_MESSAGE_LIMIT = 3500


def batch(said):
    """Все перемены одного прохода — одним сообщением.

    При подборе паролей за пятнадцать минут могут закрыться десятки учёток,
    и по сообщению на каждую телефон администратора звенел бы без конца.
    """
    if not said:
        return []
    messages, current = [], ''
    for text in said:
        piece = text if not current else '\n\n' + text
        if current and len(current) + len(piece) > _MESSAGE_LIMIT:
            messages.append(current)
            current = text
        else:
            current += piece
    messages.append(current[:_MESSAGE_LIMIT])
    return messages


def _load():
    try:
        with open(STATE, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _save(state):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    tmp = STATE + '.tmp'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(state, f, ensure_ascii=False)
    os.replace(tmp, STATE)


def main():
    import app as app_module
    application = app_module.create_app()
    with application.app_context():
        problems = app_module._system_problems()
    now = {p['key']: {'title': p['title'], 'body': p['body'],
                      **({'done': p['done']} if p.get('done') else {})}
           for p in problems}
    for text in batch(changes(_load(), now)):
        subprocess.run(['bash', NOTIFY, text], check=False, timeout=60)
    _save(now)
    return 0


if __name__ == '__main__':
    sys.exit(main())
