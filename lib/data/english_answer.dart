/// 英语打字题的容错判定。纯函数：不依赖 UI、不依赖存储，可单测。
///
/// 规则来自 basic-english（MIT）的判定思路，按本项目需要收敛为：
/// - 归一小写、去标点、合并空白、展开常见缩写；
/// - 同义词与 telegraph 风格写法归一（hi/hello、thanks/thank you 等）；
/// - 数字等价（twenty ↔ 20、one hundred ↔ 100）；
/// - 冠词容忍（a / an / the）；
/// - 子串包含：长短比较短，比例 ≥ 0.6 也算对；
/// - Levenshtein 容错：目标长度 ≥ 5 时至少容忍 1 个编辑，
///   更长时按 `floor((len-1)/5)` 放宽（约 10 字容忍 1 个、11+ 容忍 2 个）。
library;

const Map<String, String> _kContractions = <String, String>{
  r"i'm": 'i am',
  r"it's": 'it is',
  r"that's": 'that is',
  r"what's": 'what is',
  r"he's": 'he is',
  r"she's": 'she is',
  r"there's": 'there is',
  r"here's": 'here is',
  r"don't": 'do not',
  r"doesn't": 'does not',
  r"isn't": 'is not',
  r"aren't": 'are not',
  r"can't": 'can not',
  r"won't": 'will not',
  r"i'll": 'i will',
  r"i've": 'i have',
  r"i'd": 'i would',
  r"we're": 'we are',
  r"you're": 'you are',
  r"they're": 'they are',
  r"let's": 'let us',
};

/// 规范化同义词：键会被替换成值（整词替换）。
const Map<String, String> _kSynonyms = <String, String>{
  'hi': 'hello',
  'hey': 'hello',
  'thanks': 'thank you',
  'bye': 'goodbye',
  'mum': 'mom',
  'mummy': 'mom',
  'mama': 'mom',
  'colour': 'color',
  'toilet': 'bathroom',
  'restroom': 'bathroom',
  'wc': 'bathroom',
  'ok': 'okay',
};

/// 数字词 → 数字串。多词形式先匹配（长的在前）。
const Map<String, String> _kNumberWords = <String, String>{
  'one thousand': '1000',
  'one hundred': '100',
  'zero': '0',
  'one': '1',
  'two': '2',
  'three': '3',
  'four': '4',
  'five': '5',
  'six': '6',
  'seven': '7',
  'eight': '8',
  'nine': '9',
  'ten': '10',
  'eleven': '11',
  'twelve': '12',
  'thirteen': '13',
  'fourteen': '14',
  'fifteen': '15',
  'sixteen': '16',
  'seventeen': '17',
  'eighteen': '18',
  'nineteen': '19',
  'twenty': '20',
  'thirty': '30',
  'forty': '40',
  'fifty': '50',
  'sixty': '60',
  'seventy': '70',
  'eighty': '80',
  'ninety': '90',
};

const Set<String> _kArticles = <String>{'a', 'an', 'the'};

/// 小写、展开缩写、去标点、压空白。
String normalizeEnglishAnswer(String input) {
  var s = input.toLowerCase().trim();
  s = s.replaceAll('’', "'");
  s = s.replaceAll(RegExp(r"[^a-z0-9' ]+"), ' ');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final entry in _kContractions.entries) {
    s = s.replaceAllMapped(
      RegExp('(^| )${RegExp.escape(entry.key)}( |\$)'),
      (m) => '${m[1]}${entry.value}${m[2]}',
    );
  }
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _canonical(String input, {bool ignoreArticles = true}) {
  var s = normalizeEnglishAnswer(input);
  for (final entry in _kSynonyms.entries) {
    s = s.replaceAllMapped(
      RegExp('(^| )${RegExp.escape(entry.key)}( |\$)'),
      (m) => '${m[1]}${entry.value}${m[2]}',
    );
  }
  // 数字词折叠：先多词后单词，按空格切分后逐词替换。
  var tokens = s.split(' ');
  final folded = <String>[];
  for (var i = 0; i < tokens.length; i++) {
    if (i + 1 < tokens.length) {
      final two = '${tokens[i]} ${tokens[i + 1]}';
      final n = _kNumberWords[two];
      if (n != null) {
        folded.add(n);
        i++;
        continue;
      }
    }
    folded.add(_kNumberWords[tokens[i]] ?? tokens[i]);
  }
  tokens = folded;
  if (ignoreArticles) {
    final kept = tokens.where((t) => !_kArticles.contains(t)).toList();
    if (kept.isNotEmpty) tokens = kept;
  }
  return tokens.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 比较用户输入与目标答案是否算对。目标可用 `/` 分隔多个可接受答案；
/// 括号是注释或备选写法（`Hello (informal)`、`mom (mum)`），
/// 整段去掉与括号内单独拿出都算可接受答案。
bool matchesEnglishAnswer({
  required String input,
  required String target,
  bool ignoreArticles = true,
}) {
  if (input.trim().isEmpty) return false;
  for (final alt in target.split('/')) {
    final one = alt.trim();
    if (one.isEmpty) continue;
    for (final candidate in _expandParentheticals(one)) {
      if (_matchesOne(input, candidate, ignoreArticles: ignoreArticles)) {
        return true;
      }
    }
  }
  return false;
}

/// 括号展开：原文、去掉括号段后的文本、以及每个括号内的内容。
List<String> _expandParentheticals(String text) {
  final group = RegExp(r'\(([^)]*)\)');
  final inner = <String>[
    for (final m in group.allMatches(text))
      if ((m[1] ?? '').trim().isNotEmpty) m[1]!.trim(),
  ];
  final stripped = text.replaceAll(group, ' ').trim();
  return <String>[
    text,
    if (stripped.isNotEmpty && stripped != text) stripped,
    ...inner,
  ];
}

bool _matchesOne(
  String input,
  String target, {
  required bool ignoreArticles,
}) {
  final a = _canonical(input, ignoreArticles: ignoreArticles);
  final b = _canonical(target, ignoreArticles: ignoreArticles);
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;

  // 子串包含只用于句子/短语（目标含空格）：'at' 判对 'cat'、'cats' 判对 'cat'
  // 都是错的；单词的笔误交给下面的 Levenshtein。
  if (b.contains(' ')) {
    final shorter = a.length <= b.length ? a : b;
    final longer = a.length <= b.length ? b : a;
    if (longer.contains(shorter) &&
        shorter.length / longer.length >= 0.6) {
      return true;
    }
  }

  // Levenshtein 容错：目标长度 ≥ 5 才放宽。
  if (b.length < 5) return false;
  // 数字不同的句子不算近拼写（'I have 2 cats' ≠ 'I have 20 cats'）。
  String digitsOf(String s) =>
      RegExp(r'\d+').allMatches(s).map((m) => m[0]).join(',');
  if (digitsOf(a) != digitsOf(b)) return false;
  final allowance = (b.length - 1) ~/ 5 < 1 ? 1 : (b.length - 1) ~/ 5;
  return _levenshtein(a, b) <= allowance;
}

int _levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i + 1;
    for (var j = 0; j < b.length; j++) {
      final cost = a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1;
      var v = prev[j + 1] + 1;
      final ins = cur[j] + 1;
      if (ins < v) v = ins;
      final sub = prev[j] + cost;
      if (sub < v) v = sub;
      cur[j + 1] = v;
    }
    prev = cur;
  }
  return prev[b.length];
}
