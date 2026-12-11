"""Слишком простой пароль — какой подбирают первым.

Подбор начинают не с «aZ7#q…», а со списка: 12345678, qwerty123,
password1, дата рождения, номер телефона, «пароль» в английской раскладке
(gfhjkm). Замок на учётке (login_guard.py) даёт подборщику всего несколько
попыток — и если пароль из этого списка, их хватает. Поэтому такие пароли
не принимаем вовсе: человек видит «Слишком простой пароль» и придумывает
другой.

Те же правила — в приложении (lib/utils/password_rules.dart), чтобы
сообщение появлялось сразу, пока человек набирает. Списки должны совпадать:
это проверяет tests/test_password_rules.py.
"""

import re
from datetime import date

# Пароли целиком — самые частые из утёкших баз, от восьми знаков (короче
# и так не примем), плюс здешние: город, завод, «пароль» и «привет» в
# английской раскладке.
# BEGIN COMMON
COMMON = frozenset('''
password password1 password12 password123 passw0rd p@ssw0rd p@ssword
mypassword newpassword 1password pass1234 pass12345 mypass123
qwertyui qwertyuiop qwerty12 qwerty123 qwerty1234 qwerty123456 123456qwerty
1q2w3e4r 1q2w3e4r5t 1q2w3e4r5t6y q1w2e3r4 q1w2e3r4t5 1qaz2wsx 1qazxsw2
zaq12wsx zaq1zaq1 qazwsxedc qwer1234 asdf1234 zxcv1234 asdfghjk asdfghjkl
zxcvbnm1 zxcvbnm123 qweasdzxc qweasd123 123qweasd 123qweasdzxc 1234qwer
12345qwert qwertyuio iloveyou iloveyou1 sunshine princess football
baseball superman starwars whatever trustno1 welcome1 letmein1 master123
admin123 admin1234 administrator abc12345 abcd1234 aa123456 aa12345678
a1234567 a12345678 12345678a 123456789a 11223344 12341234 123123123
112233445566 1234567890 0987654321 1234554321 12344321 147258369 159753456
159357456 741852963 963852741 789456123 123654789 147852369 147896325
gfhjkm123 gfhjkm1234 gfhjkmgfhjkm parol123 parol1234 parolparol privet123
ghbdtn123 kazakhstan kazakhstan1 astana123 almaty123 semey123 semei123
semeng123 samsung1 samsung123 iphone123 google123 internet computer
monkey123 dragon123 shadow123 michael1 jennifer liverpool chelsea1
barcelona realmadrid manchester arsenal1 juventus ronaldo7 messi10
1q2w3e4r5 secret123 changeme changeme1 default1 temppass test1234 testtest
guest123 user1234 login123 love1234 пароль12 пароль123 пароль1234
привет12 привет123 йцукен123 йцукенгш 12345йцукен любовь123
'''.split())
# END COMMON

# Основы: с цифрами и знаками по краям — то же самое. «qwerty2024!»,
# «Password#1», «123admin» подбирают тем же списком с приписками.
# BEGIN BASES
BASES = frozenset('''
password passw0rd p@ssw0rd p@ssword pass passwd mypassword qwerty qwertyuiop
qwer qwe asdf asdfgh asdfghjkl zxcv zxcvbn zxcvbnm qazwsx qweasd qweasdzxc
1qaz zaq1 q1w2e3 1q2w3e admin administrator root user guest test login
welcome letmein iloveyou love abc abcd abcdef parol gfhjkm privet ghbdtn
пароль привет йцукен фывапр kazakhstan astana almaty semey semei semeng
semipalatinsk samsung iphone google monkey dragon master secret changeme
default football sunshine princess superman batman
'''.split())
# END BASES

# Подряд на клавиатуре: ряды, столбцы и «змейки». Пароль, целиком
# лежащий в одной из этих строк (или в ней же задом наперёд), набран не
# головой, а пальцем по клавишам.
# BEGIN WALKS
WALKS = (
    '1234567890-=',
    'qwertyuiop[]',
    "asdfghjkl;'",
    'zxcvbnm,./',
    '!@#$%^&*()_+',
    'йцукенгшщзхъ',
    'фывапролджэ',
    'ячсмитьбю.',
    '1qaz2wsx3edc4rfv5tgb6yhn7ujm8ik,9ol.0p;/',
    'qazwsxedcrfvtgbyhnujmikolp',
    'zaq12wsxcde34rfvbgt56yhnmju78ik,.lo90p;/',
    '1q2w3e4r5t6y7u8i9o0p',
    'q1w2e3r4t5y6u7i8o9p0',
    'qweasdzxcrtyfghvbnuiojklm,.',
)
# END WALKS

_EDGES = re.compile(r'^[\d\W_]+|[\d\W_]+$')
_DATE_SEPARATORS = re.compile(r'[.\-/ ]')
_PHONE_SEPARATORS = re.compile(r'[+\-() ]')


def _digit_run(password):
    """«12345678», «87654321», «01234567» — цифры подряд по порядку."""
    if not password.isdigit() or len(password) < 3:
        return False
    steps = {int(b) - int(a) for a, b in zip(password, password[1:])}
    return steps in ({1}, {-1})


def _repeats(password):
    """«12341234», «abcabcabc», «qweqweqwe» — короткий кусок по кругу."""
    for size in range(1, 5):
        if size * 2 > len(password):
            break
        block = password[:size]
        if (block * (len(password) // size + 1))[:len(password)] == password:
            return True
    return False


def _keyboard_walk(password):
    if len(password) < 6:
        return False
    return any(password in walk or password in walk[::-1] for walk in WALKS)


def _is_date(digits):
    """«01011990», «19900101», «12.05.1987» — день рождения."""
    if len(digits) != 8 or not digits.isdigit():
        return False
    for day, month, year in ((digits[:2], digits[2:4], digits[4:]),
                             (digits[6:], digits[4:6], digits[:4]),
                             (digits[2:4], digits[:2], digits[4:])):
        try:
            when = date(int(year), int(month), int(day))
        except ValueError:
            continue
        if 1930 <= when.year <= 2040:
            return True
    return False


def _is_phone(digits):
    """Номер мобильного: его знает каждый, кто хоть раз звонил."""
    if not digits.isdigit():
        return False
    return ((len(digits) == 11 and digits[:2] in ('87', '77'))
            or (len(digits) == 10 and digits[0] == '7'))


def too_simple(password):
    """Пароль из тех, что подбирают первыми."""
    p = (password or '').strip().lower()
    if not p:
        return False
    if len(set(p)) <= 2 or _digit_run(p) or _repeats(p):
        return True
    if p in COMMON:
        return True
    base = _EDGES.sub('', p)
    if base in BASES or (base and _repeats(base) and len(base) <= 4):
        return True
    if _keyboard_walk(p) or (len(base) >= 6 and _keyboard_walk(base)):
        return True
    if _DATE_SEPARATORS.sub('', p).isdigit():
        if _is_date(_DATE_SEPARATORS.sub('', p)):
            return True
    if _PHONE_SEPARATORS.sub('', p).isdigit():
        if _is_phone(_PHONE_SEPARATORS.sub('', p)):
            return True
    return False
