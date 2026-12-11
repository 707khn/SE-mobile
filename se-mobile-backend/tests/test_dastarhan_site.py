"""Сайт «Дастархан» на /dastarhan/: страница, приложение (PWA), фото блюд и ничего лишнего с диска."""

import json
import re


def test_root_redirects_to_slash(client):
    r = client.get('/dastarhan')
    assert r.status_code == 301
    assert r.headers['Location'].endswith('/dastarhan/')


def test_index_is_html(client):
    r = client.get('/dastarhan/')
    assert r.status_code == 200
    assert r.mimetype == 'text/html'
    assert r.headers['Cache-Control'] == 'no-cache'
    body = r.get_data(as_text=True)
    assert 'Дастархан' in body
    assert 'manifest.webmanifest' in body


def test_pwa_files(client):
    r = client.get('/dastarhan/manifest.webmanifest')
    assert r.status_code == 200
    assert r.mimetype == 'application/manifest+json'
    manifest = json.loads(r.get_data(as_text=True))
    # Относительные адреса: приложение живёт в /dastarhan/, а не в корне.
    assert manifest['start_url'] == './'
    assert manifest['scope'] == './'
    for icon in manifest['icons']:
        assert client.get('/dastarhan/' + icon['src']).status_code == 200

    r = client.get('/dastarhan/sw.js')
    assert r.status_code == 200
    assert r.mimetype == 'application/javascript'
    assert r.headers['Cache-Control'] == 'no-cache'


def test_service_worker_files_exist(client):
    # Всё, что service worker кладёт в память телефона при установке,
    # должно отдаваться, иначе установка сорвётся целиком.
    sw = client.get('/dastarhan/sw.js').get_data(as_text=True)
    line = next(l for l in sw.splitlines() if l.startswith('const ASSETS'))
    files = json.loads(line.split('=', 1)[1].strip().rstrip(';')
                       .replace("'", '"'))
    for name in files:
        r = client.get('/dastarhan/' + name.lstrip('./'))
        assert r.status_code == 200, name


def test_every_dish_photo_served(client):
    body = client.get('/dastarhan/').get_data(as_text=True)
    photos = sorted(set(re.findall(r'img/\d+\.webp', body)))
    assert len(photos) >= 30
    for name in photos:
        r = client.get('/dastarhan/' + name)
        assert r.status_code == 200, name
        assert r.mimetype == 'image/webp'
        assert r.data[:4] == b'RIFF'


def test_other_files_not_served(client):
    for name in ('dastarhan_site.py', 'app.py', '..%2Fapp.py',
                 'img/../../app.py', 'img/', 'nope.html'):
        assert client.get(f'/dastarhan/{name}').status_code == 404, name
    assert client.get('/dastarhan/../app.py').status_code == 404
