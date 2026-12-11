/// Слишком простой пароль — какой подбирают первым.
///
/// Те же правила, что на сервере (se-mobile-backend/password_rules.py):
/// здесь — чтобы «Слишком простой пароль» появлялось сразу, пока человек
/// набирает, а не после нажатия «Сохранить». Решает всё равно сервер.
/// Списки должны совпадать с серверными — это проверяет
/// se-mobile-backend/tests/test_password_rules.py.
library;

// Пароли целиком — самые частые из утёкших баз, от восьми знаков.
// BEGIN COMMON
const Set<String> _common = {
  '0987654321', '11223344', '112233445566', '123123123', '12341234', '12344321',
  '1234554321', '1234567890', '123456789a', '12345678a', '123456qwerty', '12345qwert',
  '12345йцукен', '1234qwer', '123654789', '123qweasd', '123qweasdzxc', '147258369',
  '147852369', '147896325', '159357456', '159753456', '1password', '1q2w3e4r',
  '1q2w3e4r5', '1q2w3e4r5t', '1q2w3e4r5t6y', '1qaz2wsx', '1qazxsw2', '741852963',
  '789456123', '963852741', 'a1234567', 'a12345678', 'aa123456', 'aa12345678',
  'abc12345', 'abcd1234', 'admin123', 'admin1234', 'administrator', 'almaty123',
  'arsenal1', 'asdf1234', 'asdfghjk', 'asdfghjkl', 'astana123', 'barcelona',
  'baseball', 'changeme', 'changeme1', 'chelsea1', 'computer', 'default1',
  'dragon123', 'football', 'gfhjkm123', 'gfhjkm1234', 'gfhjkmgfhjkm', 'ghbdtn123',
  'google123', 'guest123', 'iloveyou', 'iloveyou1', 'internet', 'iphone123',
  'jennifer', 'juventus', 'kazakhstan', 'kazakhstan1', 'letmein1', 'liverpool',
  'login123', 'love1234', 'manchester', 'master123', 'messi10', 'michael1',
  'monkey123', 'mypass123', 'mypassword', 'newpassword', 'p@ssw0rd', 'p@ssword',
  'parol123', 'parol1234', 'parolparol', 'pass1234', 'pass12345', 'passw0rd',
  'password', 'password1', 'password12', 'password123', 'princess', 'privet123',
  'q1w2e3r4', 'q1w2e3r4t5', 'qazwsxedc', 'qweasd123', 'qweasdzxc', 'qwer1234',
  'qwerty12', 'qwerty123', 'qwerty1234', 'qwerty123456', 'qwertyui', 'qwertyuio',
  'qwertyuiop', 'realmadrid', 'ronaldo7', 'samsung1', 'samsung123', 'secret123',
  'semei123', 'semeng123', 'semey123', 'shadow123', 'starwars', 'sunshine',
  'superman', 'temppass', 'test1234', 'testtest', 'trustno1', 'user1234',
  'welcome1', 'whatever', 'zaq12wsx', 'zaq1zaq1', 'zxcv1234', 'zxcvbnm1',
  'zxcvbnm123', 'йцукен123', 'йцукенгш', 'любовь123', 'пароль12', 'пароль123',
  'пароль1234', 'привет12', 'привет123',
};
// END COMMON

// Основы: с цифрами и знаками по краям — то же самое.
// BEGIN BASES
const Set<String> _bases = {
  '1q2w3e', '1qaz', 'abc', 'abcd', 'abcdef', 'admin',
  'administrator', 'almaty', 'asdf', 'asdfgh', 'asdfghjkl', 'astana',
  'batman', 'changeme', 'default', 'dragon', 'football', 'gfhjkm',
  'ghbdtn', 'google', 'guest', 'iloveyou', 'iphone', 'kazakhstan',
  'letmein', 'login', 'love', 'master', 'monkey', 'mypassword',
  'p@ssw0rd', 'p@ssword', 'parol', 'pass', 'passw0rd', 'passwd',
  'password', 'princess', 'privet', 'q1w2e3', 'qazwsx', 'qwe',
  'qweasd', 'qweasdzxc', 'qwer', 'qwerty', 'qwertyuiop', 'root',
  'samsung', 'secret', 'semei', 'semeng', 'semey', 'semipalatinsk',
  'sunshine', 'superman', 'test', 'user', 'welcome', 'zaq1',
  'zxcv', 'zxcvbn', 'zxcvbnm', 'йцукен', 'пароль', 'привет',
  'фывапр',
};
// END BASES

// Подряд на клавиатуре: ряды, столбцы и «змейки».
// BEGIN WALKS
const List<String> _walks = [
  '1234567890-=',
  'qwertyuiop[]',
  "asdfghjkl;'",
  'zxcvbnm,./',
  r'!@#$%^&*()_+',
  'йцукенгшщзхъ',
  'фывапролджэ',
  'ячсмитьбю.',
  '1qaz2wsx3edc4rfv5tgb6yhn7ujm8ik,9ol.0p;/',
  'qazwsxedcrfvtgbyhnujmikolp',
  'zaq12wsxcde34rfvbgt56yhnmju78ik,.lo90p;/',
  '1q2w3e4r5t6y7u8i9o0p',
  'q1w2e3r4t5y6u7i8o9p0',
  'qweasdzxcrtyfghvbnuiojklm,.',
];
// END WALKS

final RegExp _edges = RegExp(r'^[^\p{L}]+|[^\p{L}]+$', unicode: true);
final RegExp _dateSeparators = RegExp(r'[.\-/ ]');
final RegExp _phoneSeparators = RegExp(r'[+\-() ]');
final RegExp _digits = RegExp(r'^[0-9]+$');

bool _isDigits(String s) => _digits.hasMatch(s);

/// «12345678», «87654321» — цифры подряд по порядку.
bool _digitRun(String p) {
  if (!_isDigits(p) || p.length < 3) return false;
  final steps = <int>{};
  for (var i = 1; i < p.length; i++) {
    steps.add(p.codeUnitAt(i) - p.codeUnitAt(i - 1));
  }
  return steps.length == 1 && (steps.first == 1 || steps.first == -1);
}

/// «12341234», «abcabcabc» — короткий кусок по кругу.
bool _repeats(String p) {
  final chars = p.runes.toList();
  for (var size = 1; size <= 4; size++) {
    if (size * 2 > chars.length) break;
    var same = true;
    for (var i = size; i < chars.length; i++) {
      if (chars[i] != chars[i % size]) {
        same = false;
        break;
      }
    }
    if (same) return true;
  }
  return false;
}

bool _keyboardWalk(String p) {
  if (p.runes.length < 6) return false;
  for (final walk in _walks) {
    final back = String.fromCharCodes(walk.runes.toList().reversed);
    if (walk.contains(p) || back.contains(p)) return true;
  }
  return false;
}

bool _validDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1) return false;
  final last = DateTime(year, month + 1, 0).day;
  return day <= last && year >= 1930 && year <= 2040;
}

/// «01011990», «19900101», «12.05.1987» — день рождения.
bool _isDate(String d) {
  if (d.length != 8 || !_isDigits(d)) return false;
  int n(int from, int to) => int.parse(d.substring(from, to));
  return _validDate(n(4, 8), n(2, 4), n(0, 2)) ||
      _validDate(n(0, 4), n(4, 6), n(6, 8)) ||
      _validDate(n(4, 8), n(0, 2), n(2, 4));
}

/// Номер мобильного: его знает каждый, кто хоть раз звонил.
bool _isPhone(String d) {
  if (!_isDigits(d)) return false;
  return (d.length == 11 && (d.startsWith('87') || d.startsWith('77'))) ||
      (d.length == 10 && d.startsWith('7'));
}

/// Пароль из тех, что подбирают первыми.
bool isTooSimplePassword(String password) {
  final p = password.trim().toLowerCase();
  if (p.isEmpty) return false;
  if (p.runes.toSet().length <= 2 || _digitRun(p) || _repeats(p)) return true;
  if (_common.contains(p)) return true;
  final base = p.replaceAll(_edges, '');
  if (_bases.contains(base) ||
      (base.isNotEmpty && _repeats(base) && base.runes.length <= 4)) {
    return true;
  }
  if (_keyboardWalk(p) || (base.runes.length >= 6 && _keyboardWalk(base))) {
    return true;
  }
  final dateDigits = p.replaceAll(_dateSeparators, '');
  if (_isDigits(dateDigits) && _isDate(dateDigits)) return true;
  final phoneDigits = p.replaceAll(_phoneSeparators, '');
  if (_isDigits(phoneDigits) && _isPhone(phoneDigits)) return true;
  return false;
}
