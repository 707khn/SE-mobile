"""Сайт «Дастархан» — план питания на неделю, страница /dastarhan/.

Веб-приложение (PWA): анкета → меню на неделю с ценами в тенге → список
покупок; у каждого блюда фото (img/NN.webp, свободные фото с Wikimedia
Commons, авторы указаны в самом приложении). Всё статичное, лежит в
dastarhan_site/ и выкладывается вместе с сервером, как сайты Qyran и
«Я живой»: nginx править не нужно, location / и так ведёт сюда.

Исходник сайта — репозиторий 707khn/Dastarhan; чтобы обновить, замените
содержимое папки целиком и поднимите версию кэша в sw.js.

Отдаём только файлы, которые лежат в папке при запуске сервера: список
собирается один раз, и путь из адреса сверяется с ним, а не превращается
в путь на диске.
"""

import os

from flask import redirect, send_from_directory

SITE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        'dastarhan_site')
PREFIX = '/dastarhan'

_TYPES = {
    '.html': 'text/html',
    '.js': 'application/javascript',
    '.webmanifest': 'application/manifest+json',
    '.png': 'image/png',
    '.webp': 'image/webp',
}

# Меняются при каждой новой версии сайта — браузер должен переспрашивать.
_NO_CACHE = {'index.html', 'sw.js', 'manifest.webmanifest'}


def _scan():
    files = {}
    for root, _dirs, names in os.walk(SITE_DIR):
        for n in names:
            rel = os.path.relpath(os.path.join(root, n), SITE_DIR)
            rel = rel.replace(os.sep, '/')
            mimetype = _TYPES.get(os.path.splitext(n)[1].lower())
            if mimetype:
                files[rel] = mimetype
    return files


_FILES = _scan()


def _send(name):
    mimetype = _FILES.get(name)
    if mimetype is None:
        return 'Not found', 404
    if name in _NO_CACHE:
        resp = send_from_directory(SITE_DIR, name, mimetype=mimetype,
                                   max_age=0)
        resp.headers['Cache-Control'] = 'no-cache'
    else:
        resp = send_from_directory(SITE_DIR, name, mimetype=mimetype,
                                   max_age=86400)
    if mimetype in ('text/html', 'application/javascript'):
        resp.headers['Content-Type'] = mimetype + '; charset=utf-8'
    return resp


def register(app, core):

    @app.route(PREFIX, methods=['GET'])
    def dastarhan_root():
        return redirect(PREFIX + '/', code=301)

    @app.route(PREFIX + '/', methods=['GET'])
    def dastarhan_index():
        return _send('index.html')

    @app.route(PREFIX + '/<path:name>', methods=['GET'])
    def dastarhan_file(name):
        return _send(name)
