"""Слишком простой пароль (password_rules.py) — и его копия в приложении.

Сообщение «Слишком простой пароль» приложение показывает само, пока
человек набирает (lib/utils/password_rules.dart). Разойдись списки — и
человек увидел бы «можно», а сервер ответил бы «нельзя», или наоборот.
"""

import os
import re

import password_rules as rules

_DART = os.path.join(os.path.dirname(__file__), '..', '..', 'lib', 'utils',
                     'password_rules.dart')

# Те же образцы — в test/password_rules_test.dart.
WEAK = [
    '12345678', 'qwerty123', 'Qwerty2024!', 'password1', 'P@ssw0rd!',
    'gfhjkm123', '01011990', '12.05.1987', '19870512', '87771234567',
    '7771234567', '12341234', 'qweqweqwe', 'asdfghjk', '1qaz2wsx',
    'zaq12wsx', 'йцукенгш', 'Пароль2024', 'admin2024', 'semey2025',
    '11112222', 'abcabcab', 'qwertyuiop', 'Kazakhstan1', 'zxcvbnm,',
    '!@#$%^&*', 'Abc-1234',
]
STRONG = [
    'корова-зелёный-чай', 'Tr0ub4dor&3x', 'bluehorse77', '45019876',
    'Lena1985Astana', 'mysecretcat', 'qwrtz9182', 'Semey-Engineering-7',
    'Hj7#kLm2', 'Kot-4891', 'Цех-2026-ok', 'новая-длинная-фраза-2026',
]


def _dart_block(name):
    with open(_DART, encoding='utf-8') as f:
        text = f.read()
    block = text.split(f'// BEGIN {name}')[1].split(f'// END {name}')[0]
    found = []
    for single, double in re.findall(r"r?'([^']*)'|\"([^\"]*)\"", block):
        found.append(single or double)
    return found


def test_weak_passwords_are_refused():
    assert [p for p in WEAK if not rules.too_simple(p)] == []


def test_normal_passwords_pass():
    assert [p for p in STRONG if rules.too_simple(p)] == []


def test_app_has_the_same_lists():
    assert set(_dart_block('COMMON')) == set(rules.COMMON)
    assert set(_dart_block('BASES')) == set(rules.BASES)
    assert tuple(_dart_block('WALKS')) == rules.WALKS


def test_app_has_the_same_samples():
    dart_test = os.path.join(os.path.dirname(__file__), '..', '..', 'test',
                             'password_rules_test.dart')
    with open(dart_test, encoding='utf-8') as f:
        text = f.read()
    for sample in WEAK + STRONG:
        assert f"'{sample}'" in text, sample
