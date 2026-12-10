"""Сайт приюта «Я живой» на /ya-zhivoy/: страница, приложение (PWA) и ничего лишнего с диска."""

import json


def test_root_redirects_to_slash(client):
    r = client.get('/ya-zhivoy')
    assert r.status_code == 301
    assert r.headers['Location'].endswith('/ya-zhivoy/')


def test_index_is_html(client):
    r = client.get('/ya-zhivoy/')
    assert r.status_code == 200
    assert r.mimetype == 'text/html'
    assert r.headers['Cache-Control'] == 'no-cache'
    body = r.get_data(as_text=True)
    assert 'Я живой' in body
    assert 'manifest.webmanifest' in body


def test_pwa_files(client):
    r = client.get('/ya-zhivoy/manifest.webmanifest')
    assert r.status_code == 200
    assert r.mimetype == 'application/manifest+json'
    manifest = json.loads(r.get_data(as_text=True))
    # Относительные адреса: приложение живёт в /ya-zhivoy/, а не в корне.
    assert manifest['start_url'] == './'
    assert manifest['scope'] == './'
    for icon in manifest['icons']:
        assert client.get('/ya-zhivoy/' + icon['src']).status_code == 200

    r = client.get('/ya-zhivoy/sw.js')
    assert r.status_code == 200
    assert r.mimetype == 'application/javascript'
    assert r.headers['Cache-Control'] == 'no-cache'


def test_service_worker_files_exist(client):
    # Всё, что service worker кладёт в память телефона, должно отдаваться,
    # иначе установка приложения сорвётся целиком.
    sw = client.get('/ya-zhivoy/sw.js').get_data(as_text=True)
    line = next(l for l in sw.splitlines() if l.startswith('const FILES'))
    files = json.loads(line.split('=', 1)[1].strip().rstrip(';'))
    for name in files:
        r = client.get('/ya-zhivoy/' + name.lstrip('./'))
        assert r.status_code == 200, name


def test_images_served(client):
    r = client.get('/ya-zhivoy/img/rex.webp')
    assert r.status_code == 200
    assert r.mimetype == 'image/webp'
    assert r.data[:4] == b'RIFF'


def test_other_files_not_served(client):
    for name in ('ya_zhivoy_site.py', 'app.py', '..%2Fapp.py',
                 'img/../../app.py', 'img/', 'nope.html'):
        assert client.get(f'/ya-zhivoy/{name}').status_code == 404, name
    assert client.get('/ya-zhivoy/../app.py').status_code == 404
