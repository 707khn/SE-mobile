"""Сайт приюта «Я живой» (Астана) — страница /ya-zhivoy/.

Некоммерческий сайт приюта для животных и его приложение (PWA): каталог
питомцев, как помочь, контакты. Всё статичное, лежит в ya_zhivoy_site/ и
выкладывается вместе с сервером, как сайт Qyran (qyran_site.py): nginx
править не нужно, location / и так ведёт сюда.

Приложение ставится на телефон только с https-адреса, поэтому и живёт здесь.
Все пути в сайте относительные, так что ему всё равно, в какой он папке.

Отдаём только файлы, которые лежат в папке при запуске сервера: список
собирается один раз, и путь из адреса сверяется с ним, а не превращается
в путь на диске.
"""

import os

from flask import redirect, send_from_directory

SITE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        'ya_zhivoy_site')
PREFIX = '/ya-zhivoy'

_TYPES = {
    '.html': 'text/html',
    '.js': 'application/javascript',
    '.webmanifest': 'application/manifest+json',
    '.png': 'image/png',
    '.webp': 'image/webp',
    '.jpg': 'image/jpeg',
}

# Меняются при каждой новой версии сайта — браузер должен переспрашивать.
# sw.js особенно: по нему телефон узнаёт, что вышла новая версия.
_NO_CACHE = {'index.html', 'sw.js', 'manifest.webmanifest', 'poster.html'}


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
    if mimetype == 'text/html' or mimetype == 'application/javascript':
        resp.headers['Content-Type'] = mimetype + '; charset=utf-8'
    return resp


def register(app, core):

    @app.route(PREFIX, methods=['GET'])
    def ya_zhivoy_root():
        return redirect(PREFIX + '/', code=301)

    @app.route(PREFIX + '/', methods=['GET'])
    def ya_zhivoy_index():
        return _send('index.html')

    @app.route(PREFIX + '/<path:name>', methods=['GET'])
    def ya_zhivoy_file(name):
        return _send(name)
