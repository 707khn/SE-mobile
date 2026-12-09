"""Сайт Qyran AI — страница /qyran/.

Qyran AI (прогноз отказов оборудования) своего сервера не имеет: тревоги и
пуши уже идут через этот (qyran.py). Сайт продукта — одна статическая
страница с логотипом, поэтому он лежит здесь же, в qyran_site/, и
выкладывается вместе с сервером.

Отдаём из питона, а не из nginx: location / и так ведёт сюда, и для адреса
https://api.se-btrz.com/qyran/ не нужно править рабочий конфиг nginx (его
секцию 443 дописал certbot, см. deploy/README.md).

Отдаём только файлы из белого списка: никакой путь из адреса не
превращается в путь на диске.
"""

import os

from flask import redirect, send_from_directory

SITE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'qyran_site')

_FILES = {
    'logo.png': 'image/png',
    'favicon.png': 'image/png',
}


def register(app, core):

    @app.route('/qyran', methods=['GET'])
    def qyran_site_root():
        return redirect('/qyran/', code=301)

    @app.route('/qyran/', methods=['GET'])
    def qyran_site_index():
        resp = send_from_directory(SITE_DIR, 'index.html',
                                   mimetype='text/html', max_age=0)
        # Страницу правят — браузер переспрашивает, а не держит старую.
        resp.headers['Cache-Control'] = 'no-cache'
        return resp

    @app.route('/qyran/<name>', methods=['GET'])
    def qyran_site_file(name):
        mimetype = _FILES.get(name)
        if mimetype is None:
            return 'Not found', 404
        return send_from_directory(SITE_DIR, name, mimetype=mimetype,
                                   max_age=86400)
