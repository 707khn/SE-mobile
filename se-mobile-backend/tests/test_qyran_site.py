"""Сайт Qyran AI на /qyran/: страница, картинки и ничего лишнего с диска."""


def test_root_redirects_to_slash(client):
    r = client.get('/qyran')
    assert r.status_code == 301
    assert r.headers['Location'].endswith('/qyran/')


def test_index_is_html(client):
    r = client.get('/qyran/')
    assert r.status_code == 200
    assert r.mimetype == 'text/html'
    assert r.headers['Cache-Control'] == 'no-cache'
    body = r.get_data(as_text=True)
    assert '<title>Qyran AI</title>' in body
    # Картинки страница берёт по относительному адресу — они должны быть.
    assert 'src="logo.png"' in body


def test_images_served(client):
    for name in ('logo.png', 'favicon.png'):
        r = client.get(f'/qyran/{name}')
        assert r.status_code == 200, name
        assert r.mimetype == 'image/png'
        assert r.data[:8] == b'\x89PNG\r\n\x1a\n'


def test_other_files_not_served(client):
    for name in ('index.html', 'qyran_site.py', '..%2Fapp.py', 'app.py'):
        assert client.get(f'/qyran/{name}').status_code == 404, name
    assert client.get('/qyran/../app.py').status_code == 404
