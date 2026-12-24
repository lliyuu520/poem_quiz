import 'dart:math';

import '../models/poem.dart';
import '../models/question.dart';
import 'chengyu.dart';
import 'math.dart';
import 'poems.dart';
import 'words.dart';

/// 出题引擎：从题库生成一轮题目。
///
/// 设计要点：
/// - 每道题只围绕「一句」出题，避免长句在手机上撑破布局；
/// - 所有干扰项都从别的诗里取，保证答案唯一；
/// - 填空题挖掉半句，字池里混入同诗其他句的字，防止靠猜上下文蒙对。
class QuizEngine {
  QuizEngine({required this.poems, Random? random}) : _random = random ?? Random();

  final List<Poem> poems;
  final Random _random;

  static const int _minLineLength = 4;

  /// 生成 [count] 道题，尽量不重复。
  ///
  /// [kinds] 为空时全部题型都可能出现。优先从 [preferPoemIds] 里出题
  /// （错题重练用），用完后回落到其余候选。
  ///
  /// [preferPoemIds] 是错题重练的优先条目（只影响前 3 题）。
  ///
  /// [practicedIds] 里已有的条目**排在后面**：一局先出没练过的，练完了才回头。
  /// 大题库存（数学 488 条）单局只能覆盖百分之几，没有这条规则时每局都在
  /// 随机撒点，孩子做十局也感觉不到在往前走。排除逻辑在引擎里做，因为只有
  /// 引擎知道当前范围的题池是哪一批。
  ///
  /// 这条规则只影响**顺序**，不影响年级权重与题型配比：没练过的条目内部仍然
  /// 按 [gradeWeights] 加权抽样，所以不会因为「先练新的」打乱各年级配比。
  ///
  /// [excludePoemIds] 中的诗完全不出题（生涯模式已掌握的诗）。
  /// [gradeWeights] 决定题库范围与各年级的相对频率（学龄分层）：
  /// 键为年级、值为权重，如三年级为 `{1: 0.25, 2: 0.5, 3: 1}`。
  /// [optionCount] 控制选择题选项个数，需 ≥ 2。
  ///
  /// [kindWeights] 是题型抽样权重（空表示等权），配合难度策略使用：轻松多出认读题，
  /// 挑战多出接句/补句这类需要主动回忆的题。
  ///
  /// [kindShareCaps] 是每种题型在一局内最多占的比例（如 `{englishCase: 0.25}`
  /// 表示最多占四分之一），补 [kindWeights] 管不到的地方：权重只调「谁更容易
  /// 被抽到」，但题型的天花板由题池结构决定——英语字母条目只能出大小写题，
  /// 而字母占一年级题池的一半，光靠权重压不住。
  ///
  /// 上限只在可选题型多于一种时生效；调用方只点了这一种题型时无视上限，
  /// 否则「只练大小写」会连一局都凑不满。被上限挡住的条目从待选池里消耗掉
  /// 但不计入已用，后续由别的条目补足题数——所以压的是题型占比，不是整局长度。
  ///
  /// [farDistractors] 把干扰项取得更远（轻松策略），
  /// [sameGroupDistractors] 优先取同朝代作者/同作者标题（挑战策略）。
  List<Question> generate({
    int count = 10,
    Set<QuestionKind>? kinds,
    List<String> preferPoemIds = const <String>[],
    Set<String> excludePoemIds = const <String>{},
    Set<String> practicedIds = const <String>{},
    Set<String> masteredIds = const <String>{},
    int optionCount = 4,
    Map<int, double> gradeWeights = const <int, double>{},
    Map<QuestionKind, double> kindWeights = const <QuestionKind, double>{},
    Map<QuestionKind, double> kindShareCaps = const <QuestionKind, double>{},
    bool farDistractors = false,
    bool sameGroupDistractors = false,
  }) {
    final enabled = kinds == null || kinds.isEmpty ? QuestionKind.values.toSet() : kinds;
    final options = max(2, optionCount);
    final bias = _Bias(far: farDistractors, sameGroup: sameGroupDistractors);
    final used = <String>{};

    /// 各题型已出的题数，用于 [kindShareCaps] 判上限。
    final kindCount = <QuestionKind, int>{};
    // 只点了一种题型时无视上限，否则定向练一种题型会凑不满一局。
    final capsActive = enabled.length > 1;
    int capFor(QuestionKind k) {
      final share = kindShareCaps[k];
      if (share == null) return count;
      return max(1, (count * share).floor());
    }

    /// 已经出过题的诗。一局内每首诗只出一次，否则同一首诗会占掉多个题位。
    final usedPoems = <String>{};
    final result = <Question>[];

    // 年级决定题库范围；生涯模式再排除已掌握的诗。
    final available = poems
        .where((p) => gradeWeights.containsKey(p.grade) && !excludePoemIds.contains(p.id))
        .toList();
    if (available.isEmpty) return result;

    // 错题优先：偏好诗先出（最多前 3 题），其余按加权抽样消耗。
    // 已掌握（3 级）条目即使还在错题本里也不走错题优先——它属于队尾队列。
    final preferred = available
        .where((p) => preferPoemIds.contains(p.id) && !masteredIds.contains(p.id))
        .toList()
      ..shuffle(_random);
    final pendingPreferred = <Poem>[...preferred];

    // 未练优先：已练过的条目排到队尾，没练过的先出。
    //
    // 只在**还剩没练过的**时候生效——全练完了就退回原来的加权抽样，
    // 否则做满一轮之后每局都出不了题。这条不影响年级权重：两个队列内部
    // 都仍按 gradeWeights 加权抽样。
    final fresh = <Poem>[];
    final seen = <Poem>[];
    final mastered = <Poem>[];
    for (final p in available) {
      if (masteredIds.contains(p.id)) {
        mastered.add(p);
      } else if (preferPoemIds.contains(p.id)) {
        continue;
      } else {
        (practicedIds.contains(p.id) ? seen : fresh).add(p);
      }
    }
    final pendingFresh = <Poem>[...fresh];
    final pendingSeen = <Poem>[...seen];
    final pendingMastered = <Poem>[...mastered];

    while (result.length < count &&
        (pendingPreferred.isNotEmpty ||
            pendingFresh.isNotEmpty ||
            pendingSeen.isNotEmpty ||
            pendingMastered.isNotEmpty)) {
      final Poem poem;
      if (pendingPreferred.isNotEmpty &&
          (result.length < 3 ||
              (pendingFresh.isEmpty &&
                  pendingSeen.isEmpty &&
                  pendingMastered.isEmpty) ||
              _random.nextDouble() < 0.5)) {
        poem = pendingPreferred.removeAt(0);
      } else if (pendingFresh.isNotEmpty) {
        // 还没练过的先出，内部按年级加权。
        final picked = _pickWeighted(pendingFresh, gradeWeights);
        if (picked == null) break;
        poem = picked;
        pendingFresh.remove(picked);
      } else if (pendingSeen.isNotEmpty) {
        // 都练过了，回落到原来的加权抽样。
        final picked = _pickWeighted(pendingSeen, gradeWeights);
        if (picked == null) break;
        poem = picked;
        pendingSeen.remove(picked);
      } else {
        // 已掌握（3 级）排到最后：只有没有未掌握可出时才轮到它们。
        final picked = _pickWeighted(pendingMastered, gradeWeights);
        if (picked == null) break;
        poem = picked;
        pendingMastered.remove(picked);
      }

      if (usedPoems.contains(poem.id)) continue;

      final kindList = _kindOrder(enabled, kindWeights);
      for (final kind in kindList) {
        if (capsActive && (kindCount[kind] ?? 0) >= capFor(kind)) continue;
        final q = _tryMake(poem, kind, options, bias);
        if (q == null || used.contains(q.key)) continue;
        used.add(q.key);
        usedPoems.add(poem.id);
        kindCount[kind] = (kindCount[kind] ?? 0) + 1;
        result.add(q);
        break;
      }
    }

    return result;
  }

  /// 题型抽样顺序。权重为空时等权打乱；否则按权重做加权乱序
  /// （Efraimidis–Spirakis：key = u^(1/w) 降序），权重高的题型更常排在前面。
  List<QuestionKind> _kindOrder(
    Set<QuestionKind> enabled,
    Map<QuestionKind, double> weights,
  ) {
    final list = enabled.toList();
    if (weights.isEmpty) return list..shuffle(_random);

    final keyed = <({QuestionKind kind, double key})>[
      for (final k in list)
        (
          kind: k,
          key: () {
            final w = weights[k] ?? 1.0;
            if (w <= 0) return 0.0;
            return pow(_random.nextDouble(), 1.0 / w).toDouble();
          }(),
        ),
    ]..sort((a, b) => b.key.compareTo(a.key));
    return <QuestionKind>[for (final e in keyed) e.kind];
  }

  /// 按年级权重随机取一首。权重为 0 或负数的条目不参与。
  Poem? _pickWeighted(List<Poem> candidates, Map<int, double> weights) {
    final weighted = <Poem>[
      for (final p in candidates)
        if ((weights[p.grade] ?? 0) > 0) p,
    ];
    if (weighted.isEmpty) return null;

    final total = weighted.fold<double>(0, (sum, p) => sum + weights[p.grade]!);
    var roll = _random.nextDouble() * total;
    for (final p in weighted) {
      roll -= weights[p.grade]!;
      if (roll <= 0) return p;
    }
    return weighted.last;
  }

  Question? _tryMake(Poem poem, QuestionKind kind, int optionCount, _Bias bias) {
    switch (kind) {
      case QuestionKind.nextLine:
        return _nextLine(poem, optionCount, bias);
      case QuestionKind.author:
        return _author(poem, optionCount, bias);
      case QuestionKind.title:
        return _title(poem, optionCount, bias);
      case QuestionKind.blank:
        return _blank(poem);
      case QuestionKind.poemRiddle:
        return _poemRiddle(poem, optionCount, bias);
      case QuestionKind.poemScene:
        return _poemScene(poem, optionCount, bias);
      case QuestionKind.pinyinOf:
        return _pinyinOf(poem, optionCount, bias);
      case QuestionKind.wordOf:
        return _wordOf(poem, optionCount, bias);
      case QuestionKind.mathResult:
        return _mathResult(poem, optionCount, bias);
      case QuestionKind.mathBlank:
        return _mathBlank(poem, optionCount, bias);
      case QuestionKind.mathCompare:
        return _mathCompare(poem, optionCount);
      case QuestionKind.mathReverse:
        return _mathReverse(poem, optionCount, bias);
      case QuestionKind.mathWord:
        return _mathWord(poem, optionCount, bias);
      case QuestionKind.idiomBlank:
        return _idiomBlank(poem);
      case QuestionKind.idiomMeaning:
        return _idiomMeaning(poem, optionCount, bias);
      case QuestionKind.idiomPinyin:
        return _idiomPinyin(poem, optionCount, bias);
      case QuestionKind.idiomScene:
        return _idiomScene(poem, optionCount, bias);
      case QuestionKind.literaturePick:
        return _literaturePick(poem, optionCount, bias);
      case QuestionKind.xiehouyuLink:
        return _xiehouyuLink(poem, optionCount, bias);
      case QuestionKind.typoCorrect:
        return _typoCorrect(poem, optionCount, bias);
      case QuestionKind.wenyanMeaning:
        return _wenyanMeaning(poem, optionCount, bias);
      case QuestionKind.synonymOf:
        return _wordRelation(poem, QuestionKind.synonymOf, optionCount, bias);
      case QuestionKind.antonymOf:
        return _wordRelation(poem, QuestionKind.antonymOf, optionCount, bias);
      case QuestionKind.englishListen:
        return _englishListen(poem, optionCount, bias);
      case QuestionKind.englishMeaning:
        return _englishMeaning(poem, optionCount, bias);
      case QuestionKind.englishCase:
        return _englishCase(poem, optionCount, bias);
      case QuestionKind.englishSpell:
        return _englishSpell(poem);
      case QuestionKind.englishSentence:
        return _englishSentence(poem, optionCount, bias);
      case QuestionKind.englishDictation:
        return _englishDictation(poem);
      case QuestionKind.englishNumber:
        return _englishNumber(poem, optionCount, bias);
      case QuestionKind.phonicsSound:
        return _phonicsSound(poem, optionCount, bias);
      case QuestionKind.phonicsBlend:
        return _phonicsBlend(poem, optionCount, bias);
    }
  }

  /// 给汉字，选出正确读音。
  Question? _pinyinOf(Poem entry, int optionCount, _Bias bias) {
    final need = optionCount - 1;
    // 干扰项不能与本条同音，也不能是同一条目，否则选项里会出现重复答案。
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) => p.id == entry.id || p.author == entry.author,
      pool: (p) => <String>[p.author],
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.author, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.pinyinOf,
      poem: entry,
      prompt: '这个字词怎么读？',
      focus: entry.title,
      key: '${entry.id}|pinyin',
      options: options,
      answerIndex: options.indexOf(entry.author),
    );
  }

  /// 给读音，选出对应的汉字词。
  Question? _wordOf(Poem entry, int optionCount, _Bias bias) {
    final need = optionCount - 1;
    // 同理：同名字词不能当干扰项，否则选项里会有两个一样的词。
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) => p.id == entry.id || p.title == entry.title,
      pool: (p) => <String>[p.title],
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.title, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.wordOf,
      poem: entry,
      prompt: '这个读音对应哪个字词？',
      focus: entry.author,
      key: '${entry.id}|word',
      options: options,
      answerIndex: options.indexOf(entry.title),
    );
  }

  /// 算式题：选出得数。
  Question? _mathResult(Poem entry, int optionCount, _Bias bias) {
    final e = MathExpr.of(entry);
    if (e == null) return null;
    // 逆向/情境条目的题面本身就是答案（逆向题答案写进了解题思路，
    // 情境题直接给算式与得数），混进「算得数」是念答案送分，只给普通算式出。
    if (_isThinkingEntry(entry)) return null;
    final need = optionCount - 1;

    // 干扰项是别的算式得数，按与正确答案的接近程度取（7 的邻居比 90 更有迷惑性）；
    // 文本相同的得数必须排除，否则选项里会出现两个正确答案。
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      pool: (p) => <String>[p.author],
      numericHint: e.result,
      excludeText: '${e.result}',
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>['${e.result}', ...distractors]..shuffle(_random);
    final prompt = switch (e.op) {
      '+' => '把两个数合起来，得数是多少？',
      '-' => '从被减数里去掉减数，还剩多少？',
      '×' => '算一算，积是多少？',
      '÷' => '算一算，商是多少？',
      _ => '算一算，得数是多少？',
    };
    return _mathQuestion(
      kind: QuestionKind.mathResult,
      entry: entry,
      prompt: prompt,
      focus: entry.title,
      options: options,
      note: MathExpr.hintOf(entry),
    );
  }

  /// 算式题：挖掉一个运算数，选出填进去的数。
  ///
  /// 只有一个未知数，方程的解唯一，所以干扰项只要排除相同数值就保证答案唯一。
  Question? _mathBlank(Poem entry, int optionCount, _Bias bias) {
    final e = MathExpr.of(entry);
    if (e == null || _isThinkingEntry(entry)) return null;
    final need = optionCount - 1;

    // 挖位：两个运算数都可能缺，先随机挑一个；挑中的位置若凑不齐干扰项
    // （题库太小时才会发生），再退到另一个位置。
    final slots = <int>[0, 1]..shuffle(_random);
    for (final slot in slots) {
      final answer = slot == 0 ? e.left : e.right;
      final distractors = _pickFromOthers(
        exclude: entry,
        count: need,
        pool: (p) => <String>[p.author],
        numericHint: answer,
        excludeText: '$answer',
        bias: bias,
        preferGroup: (p) => p.dynasty == entry.dynasty,
      );
      if (distractors.length < need) continue;

      final options = <String>['$answer', ...distractors]..shuffle(_random);
      final focus = slot == 0
          ? '□ ${e.op} ${e.right} = ${e.result}'
          : '${e.left} ${e.op} □ = ${e.result}';
      return _mathQuestion(
        kind: QuestionKind.mathBlank,
        entry: entry,
        prompt: '算式里缺了一个数，填哪个？',
        focus: focus,
        options: options,
        answerIndex: options.indexOf('$answer'),
        note: MathExpr.hintOf(entry),
        key: '${entry.id}|mathBlank|$slot',
      );
    }
    return null;
  }

  /// 算式题：算出结果后与右边的数比大小。
  ///
  /// 右边的数取「得数 ±1 或得数本身」，三种答案才会都出现；
  /// 若固定写成「算式 □ 得数」，答案恒为「=」，孩子闭眼选等号就行。
  Question? _mathCompare(Poem entry, int optionCount) {
    final e = MathExpr.of(entry);
    if (e == null || _isThinkingEntry(entry)) return null;

    const signs = <String>['>', '=', '<'];
    final delta = <int>[-1, 0, 1][_random.nextInt(3)];
    final target = e.result + delta;
    if (target < 0) return null;

    final answer = e.result > target ? 0 : (e.result == target ? 1 : 2);
    return _mathQuestion(
      kind: QuestionKind.mathCompare,
      entry: entry,
      prompt: '先算出结果，再和右边的数比一比',
      focus: '${entry.title} □ $target',
      options: signs,
      answerIndex: answer,
      note: MathExpr.hintOf(entry),
      key: '${entry.id}|mathCompare|$target',
    );
  }

  /// 思维题条目（逆向填空 / 情境应用）：`math.dart` 的生成器按分组标记，
  /// 题面写进 `lines` 首行。这两类条目只由各自的思维题型出题，见
  /// [_mathReverse] 与 [_mathWord]。
  static bool _isThinkingEntry(Poem entry) =>
      entry.dynasty == kMathReverseGroup || entry.dynasty == kMathWordGroup;

  /// 逆向填空（思维拓展题 T2）：题面是含 □ 的等式（如「7 − 4 = □ + 3」），
  /// 孩子先算出已知一侧，再反推 □ 里填几。
  ///
  /// □ 的解由题面方程反解：把题面按 □ 拆成两半，各自只含一个未知槽位，
  /// 遍历 0~10 找让等式成立的唯一值（生成器保证解在口算范围内）。
  /// `entry.author` 是验算式的得数（见 math.dart 的 [_reverseEntries]），
  /// 不是答案——答案只认方程的解。干扰项是数值相近的其他数且排除解本身，
  /// 保证唯一正确。
  Question? _mathReverse(Poem entry, int optionCount, _Bias bias) {
    if (entry.dynasty != kMathReverseGroup || entry.lines.isEmpty) return null;
    final equation = entry.lines.first;
    if (!equation.contains('□')) return null;
    final solution = _solveReverse(equation);
    if (solution == null) return null;
    final need = optionCount - 1;

    // 干扰项与 _mathBlank 同源：别的条目的得数按接近程度取，排除解本身。
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      pool: (p) => <String>[p.author],
      numericHint: solution,
      excludeText: '$solution',
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>['$solution', ...distractors]..shuffle(_random);
    return _mathQuestion(
      kind: QuestionKind.mathReverse,
      entry: entry,
      prompt: '想一想，□ 里填几两边才相等？',
      focus: equation,
      options: options,
      answerIndex: options.indexOf('$solution'),
      note: MathExpr.hintOf(entry),
    );
  }

  /// 反解逆向题面：方程恰有一个 □，其余数字已知。把题面按 □ 所在侧分成
  /// 「已知侧」（纯算式或单独数字，先求值）与「未知侧」（三段式带 x 或
  /// 单独 □），在 0~10 里找唯一让等式成立的解。生成器保证解唯一，多解
  /// 说明题面有歧义，返回 null 拒出（条目出不了题，不崩）。
  int? _solveReverse(String equation) {
    final sides = equation.split('=');
    if (sides.length != 2) return null;
    final leftHasBlank = sides[0].contains('□');
    final rightHasBlank = sides[1].contains('□');
    // 恰一个 □，两侧各至多一个；两侧都无 □ 不是逆向题。
    if (leftHasBlank == rightHasBlank) return null;
    final knownSide = (leftHasBlank ? sides[1] : sides[0]).trim();
    final unknownSide = (leftHasBlank ? sides[0] : sides[1]).trim();

    // 已知侧可能是单独数字（「a − □ = c」的 c），也可能是算式（混合形态）。
    final known = _knownValueOf(knownSide);
    if (known == null) return null;

    // 未知侧：「□ op k」/「k op □」/ 单独 □，x 在 0~10 里找唯一解。
    final parts = unknownSide.split(' ').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty || parts.length > 3) return null;
    int? solution;
    for (var x = 0; x <= 10; x++) {
      final ok = switch (parts.length) {
        1 => parts[0] == '□',
        3 => _evalWithBlank(parts, x) == known,
        _ => false,
      };
      if (!ok) continue;
      if (solution != null) return null; // 多解说明题面有歧义，拒出。
      solution = x;
    }
    return solution;
  }

  /// 已知侧求值：单独数字或三段式纯算式。
  int? _knownValueOf(String expr) {
    final single = int.tryParse(expr);
    if (single != null) return single;
    return _evalPlain(expr);
  }

  /// 纯算式求值（不含 □），格式与 [MathExpr] 相同的三段式。
  int? _evalPlain(String expr) {
    final parts = expr.split(' ').where((s) => s.isNotEmpty).toList();
    if (parts.length != 3) return null;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[2]);
    if (a == null || b == null) return null;
    return switch (parts[1]) {
      '+' => a + b,
      '-' => a - b,
      '×' => a * b,
      '÷' => b == 0 ? null : a ~/ b,
      _ => null,
    };
  }

  /// 带 □ 的三段式「x op k」或「k op x」求值。
  int? _evalWithBlank(List<String> parts, int x) {
    int? readSide(String s) => s == '□' ? x : int.tryParse(s);
    final l = readSide(parts[0]);
    final r = readSide(parts[2]);
    if (l == null || r == null) return null;
    return switch (parts[1]) {
      '+' => l + r,
      '-' => l - r,
      '×' => l * r,
      '÷' => r == 0 ? null : l ~/ r,
      _ => null,
    };
  }

  /// 情境应用题（思维拓展题 T2）：一句话情境 + 四选一得数。
  ///
  /// 情境句在 `lines` 首行，孩子自己从情境里提取算式再算得数；题干按长正文
  /// 渲染（[Question.isLongPrompt]），算式与思路留在反馈卡的 note 里，
  /// 判题后对答案用。
  Question? _mathWord(Poem entry, int optionCount, _Bias bias) {
    if (entry.dynasty != kMathWordGroup || entry.lines.isEmpty) return null;
    final e = MathExpr.of(entry);
    if (e == null) return null;
    final scene = entry.lines.first;
    final need = optionCount - 1;

    // 干扰项沿用 numericHint 近邻机制：数值接近得数的选项更有迷惑性。
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      pool: (p) => <String>[p.author],
      numericHint: e.result,
      excludeText: '${e.result}',
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>['${e.result}', ...distractors]..shuffle(_random);
    return _mathQuestion(
      kind: QuestionKind.mathWord,
      entry: entry,
      prompt: '从情境里列算式，得数是多少？',
      focus: scene,
      options: options,
      answerIndex: options.indexOf('${e.result}'),
      note: '${entry.title} = ${e.result}（${MathExpr.hintOf(entry)}）',
    );
  }

  /// 算式题统一收口：拼标题、判答案下标，并带上解题思路。
  Question _mathQuestion({
    required QuestionKind kind,
    required Poem entry,
    required String prompt,
    required String focus,
    required List<String> options,
    required String note,
    int? answerIndex,
    String? key,
  }) {
    return Question(
      kind: kind,
      poem: entry,
      prompt: prompt,
      focus: focus,
      key: key ?? '${entry.id}|${kind.name}',
      options: options,
      answerIndex: answerIndex ?? options.indexOf(entry.author),
      note: note,
    );
  }

  /// 给出第 i 句，要求选出第 i+1 句。
  Question? _nextLine(Poem poem, int optionCount, _Bias bias) {
    final need = optionCount - 1;
    final candidates = <int>[
      for (var i = 0; i < poem.lines.length - 1; i++)
        if (_plain(poem.lines[i]).length >= _minLineLength) i,
    ];
    if (candidates.isEmpty) return null;

    final i = candidates[_random.nextInt(candidates.length)];
    final focusLine = poem.lines[i];
    final correct = poem.lines[i + 1];

    // 干扰句：其他诗里、不在本题诗中的句子，长度相近优先。
    final distractors = _pickFromOthers(
      exclude: poem,
      count: need,
      lengthHint: _plain(correct).length,
      pool: (p) => p.lines.where(
        (l) => _plain(l).length >= _minLineLength && l != correct && !poem.lines.contains(l),
      ),
      bias: bias,
      preferGroup: (p) => p.dynasty == poem.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[correct, ...distractors]..shuffle(_random);

    return Question(
      kind: QuestionKind.nextLine,
      poem: poem,
      prompt: '给上一句，选出下一句',
      focus: focusLine,
      key: '${poem.title}|next|$focusLine',
      options: options,
      answerIndex: options.indexOf(correct),
    );
  }

  /// 给一句，选出作者。
  Question? _author(Poem poem, int optionCount, _Bias bias) {
    final need = optionCount - 1;
    final line = _randomLine(poem);
    if (line == null) return null;

    // 干扰项不能是同一作者，否则选项里会出现两个相同的名字。
    final distractors = _pickFromOthers(
      exclude: poem,
      count: need,
      excludePoem: (p) => p.author == poem.author,
      pool: (p) => <String>[p.author],
      bias: bias,
      preferGroup: (p) => p.dynasty == poem.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[poem.author, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.author,
      poem: poem,
      prompt: '这句诗出自哪位诗人？',
      focus: line,
      key: '${poem.title}|author|$line',
      options: options,
      answerIndex: options.indexOf(poem.author),
    );
  }

  /// 给一句，选出它出自哪首诗（同作者不同作品的干扰项也算）。
  Question? _title(Poem poem, int optionCount, _Bias bias) {
    final need = optionCount - 1;
    final line = _randomLine(poem);
    if (line == null) return null;

    // 干扰项不能与本诗同名，否则选项里会出现两个一样的标题。
    final distractors = _pickFromOthers(
      exclude: poem,
      count: need,
      excludePoem: (p) => p.title == poem.title,
      pool: (p) => <String>[p.title],
      bias: bias,
      preferGroup: (p) => p.author == poem.author,
    );
    if (distractors.length < need) return null;

    final options = <String>[poem.title, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.title,
      poem: poem,
      prompt: '出自哪一首诗？',
      focus: line,
      key: '${poem.title}|title|$line',
      options: options,
      answerIndex: options.indexOf(poem.title),
    );
  }

  /// 挖空半句，从字池里选字补全。
  Question? _blank(Poem poem) {
    final lines = <int>[
      for (var i = 0; i < poem.lines.length; i++)
        if (_plain(poem.lines[i]).length >= _minLineLength) i,
    ];
    if (lines.isEmpty) return null;

    final i = lines[_random.nextInt(lines.length)];
    final raw = poem.lines[i];
    final plain = _plain(raw);

    // 挖空的位置与长度：长句挖 3~4 字，短句挖 2 字，保证不挖空整句。
    final blankLen = plain.length <= 6 ? 2 : (plain.length <= 10 ? 3 : 4);
    final start = 1 + _random.nextInt(plain.length - blankLen - 1);
    final target = plain.substring(start, start + blankLen);

    final before = plain.substring(0, start);
    final after = plain.substring(start + blankLen);

    // 字池：答案字按出现次数精确放入（「萧萧下」需要两个「萧」），
    // 干扰字必须不在答案里，避免出现无法区分的重复字块。
    final answerSet = target.split('').toSet();
    final pool = <String>[...target.split('')];

    final samePoemChars = poem.lines
        .where((l) => l != raw)
        .expand((l) => _plain(l).split(''))
        .where((c) => !answerSet.contains(c))
        .toList()
      ..shuffle(_random);
    pool.addAll(samePoemChars.toSet().take(2));

    if (pool.length < 5) {
      final extra = poems
          .where((p) => p.id != poem.id)
          .expand((p) => p.lines.expand((l) => _plain(l).split('')))
          .where((c) => !answerSet.contains(c) && !pool.contains(c))
          .toList()
        ..shuffle(_random);
      pool.addAll(extra.take(5 - pool.length));
    }
    pool.shuffle(_random);

    return Question(
      kind: QuestionKind.blank,
      poem: poem,
      prompt: '点选字块，补全这句诗',
      focus: '$before${'□' * blankLen}$after',
      key: '${poem.title}|blank|$start|$blankLen',
      blankBefore: before,
      blankAfter: after,
      answerChars: target.split(''),
      charPool: pool,
    );
  }

  /// 线索猜诗：题干只给「朝代 + 主题」两行线索，从四首诗里猜是哪一首。
  ///
  /// 这是思维题（见 docs「思维拓展题」T1）：识别题给足信息让孩子认答案，
  /// 这题给的是**不完整**线索，孩子要在记忆里检索候选再比对。名句线索
  /// （`extraClue`）是第二档，取自答案的 `lines`（带标点），由答题页在孩子
  /// 点「看一条名句」时揭示——不点就是更难的一档，一期不做分级计分。
  ///
  /// 干扰项三条约束，缺一不可，否则线索下会出现两个说得通的答案：
  /// - 排除同名标题（凉州词两首都叫「凉州词」）；
  /// - 排除同朝代**同主题**的诗（`kPoemThemes` 已保证同朝代同主题不撞，
  ///   但标注按 id 存，这里兜底排除）；
  /// - 排除 `lines` 里**含有名句线索整句**的诗（不排除时名句线索直接泄题）。
  /// 主题未标注的诗（grade 0 拓展与 7-9 年级）出不了这道题——线索拼不完整。
  ///
  /// 有意的取舍：同朝代**未标注**主题的诗不排除——它们进不了本题的
  /// 主题线索比对（比对只在已标注条目间做），第一档「朝代 + 主题」下
  /// 语义相邻的诗（如望月思乡 vs 月下独酌）本就可能两首都说得通；这是
  /// 第一档的合理难度，第二档名句线索揭示后唯一指向答案（全题库 113 首
  /// 无跨诗整句重复，`quiz_engine_test.dart` 有线索句归属用例钉住）。
  /// 要收紧只能给全库标主题，成本高收益小，一期不做。
  Question? _poemRiddle(Poem poem, int optionCount, _Bias bias) {
    final theme = kPoemThemes[poem.id];
    if (theme == null) return null;
    final clue = _riddleLine(poem);
    if (clue == null) return null;
    final need = optionCount - 1;

    final distractors = _pickFromOthers(
      exclude: poem,
      count: need,
      // 同名标题先挡；朝代与主题相同的诗与答案在第一档线索下无法区分，
      // 名句线索整句出现在别诗里等于泄题——两者都必须排除。
      excludePoem: (p) =>
          p.id == poem.id ||
          p.title == poem.title ||
          p.dynasty == poem.dynasty && kPoemThemes[p.id] == theme ||
          p.lines.contains(clue),
      pool: (p) => <String>[p.title],
      bias: bias,
      // 同朝代的诗放一起比「唐 vs 汉」的混搭更像真的在猜。
      preferGroup: (p) => p.dynasty == poem.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[poem.title, ...distractors]..shuffle(_random);
    // 朝代行措辞：单字朝代拼「代」（唐 → 唐代）；多字朝代（南北朝、东晋、
    // 南唐）自带结尾，再叠「代」会拼出「南北朝代」「东晋代」，直接用。
    final era =
        poem.dynasty.length == 1 ? '${poem.dynasty}代' : poem.dynasty;
    return Question(
      kind: QuestionKind.poemRiddle,
      poem: poem,
      prompt: '靠两条线索，猜猜它是哪一首',
      focus: '$era诗人写的\n$theme',
      key: '${poem.id}|riddle',
      options: options,
      answerIndex: options.indexOf(poem.title),
      extraClue: clue,
    );
  }

  /// 名句线索：优先取含「主题词」的那句（线索互相印证，更像真猜谜），
  /// 否则取第一句。太短的句子信息量不足（「争渡，」），不要。
  String? _riddleLine(Poem poem) {
    final candidates = poem.lines
        .where((l) => _plain(l).length >= _minLineLength)
        .toList();
    if (candidates.isEmpty) return null;
    final theme = kPoemThemes[poem.id]!;
    final hit = candidates.where((l) => l.contains(theme)).toList();
    final pool = hit.isNotEmpty ? hit : candidates;
    return pool[_random.nextInt(pool.length)];
  }

  /// 场景选句：题干是一句生活场合，从四句诗里选出这个场合最用得上的那句。
  ///
  /// 与猜诗题方向相反——猜诗给线索找诗名，这里给场合找诗句，考的是迁移运用。
  /// 干扰项**只从别的大类取**（[PoemScene.group]）：同是「送别」的两句在
  /// 同一个场合下都说得通，混进选项就是两个正确答案。选项是诗句原文，
  /// 因此还要排除内容相同的句子（题库里没有重复句，但加条目时可能撞）。
  Question? _poemScene(Poem poem, int optionCount, _Bias bias) {
    final meta = kPoemScenes[poem.id];
    if (meta == null) return null;
    final need = optionCount - 1;

    final distractors = _pickFromOthers(
      exclude: poem,
      count: need,
      excludePoem: (p) {
        final other = kPoemScenes[p.id];
        // 未标注的诗、同大类的诗都不能当干扰项；同类两句都说得通。
        if (other == null || other.group == meta.group) return true;
        // 内容相同的句子也不能当干扰项。
        return other.line == meta.line;
      },
      pool: (p) => <String>[kPoemScenes[p.id]!.line],
      bias: bias,
    );
    if (distractors.length < need) return null;

    final options = <String>[meta.line, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.poemScene,
      poem: poem,
      prompt: '这个场合，用哪一句最合适？',
      focus: meta.scene,
      key: '${poem.id}|scene',
      options: options,
      answerIndex: options.indexOf(meta.line),
      // 场景题考的是「这句为什么适合这个场合」，只给整首诗全文不够。
      note: meta.explain,
    );
  }

  /// 成语情境套用：题干是一句生活情境，从四个成语里选出最贴切的那个。
  ///
  /// 干扰项同样只从别的大类取（[IdiomScene.group]）：同类的两个成语在
  /// 同一个情境下往往都说得通。这条比「知词义」更靠一步——释义题问
  /// 「这个意思说的是哪个成语」，情境题问「这个情形该用哪个成语」。
  Question? _idiomScene(Poem entry, int optionCount, _Bias bias) {
    final meta = kIdiomScenes[entry.title];
    if (meta == null) return null;
    final need = optionCount - 1;

    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) {
        final other = kIdiomScenes[p.title];
        return other == null || other.group == meta.group;
      },
      pool: (p) => <String>[p.title],
      bias: bias,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.title, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.idiomScene,
      poem: entry,
      prompt: '这个情形，用哪个成语最贴切？',
      focus: meta.context,
      key: '${entry.id}|idiomScene',
      options: options,
      answerIndex: options.indexOf(entry.title),
      note: _idiomMeaningOf(entry) ?? '',
    );
  }

  /// 成语选字：从四字成语中挖去一字，从其他成语里取干扰字组成字池。
  Question? _idiomBlank(Poem entry) {
    final chars = entry.title.split('');
    if (chars.length < 4) return null;

    final blankIndex = _random.nextInt(chars.length);
    final answerChar = chars[blankIndex];

    final before = chars.sublist(0, blankIndex).join();
    final after = chars.sublist(blankIndex + 1).join();

    final pool = <String>[answerChar];
    final answerSet = <String>{answerChar};

    // 优先从本题库其他成语中取干扰字（去重且不含答案字）。
    final distractors = poems
        .where((p) => p.id != entry.id)
        .expand((p) => p.title.split(''))
        .where((c) => !answerSet.contains(c))
        .toList()
      ..shuffle(_random);
    for (final c in distractors) {
      if (pool.length >= 6) break;
      if (answerSet.add(c)) pool.add(c);
    }

    // 兜底：极小题库时用常见汉字补足字池。
    if (pool.length < 4) {
      const fallback = '的一是在不了有和人这中大为上个国我以要他时来用们生到作地于出就分对成会可主发年动同工也能下过子说产种面而方后多定行学法所民得经十三之进着等部度家电力里如水化高自二理起小物现实加量都两体制机当使点从业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常文总次品式活设及管特件长求老头基资边流路级少图山统接知较将组见计别她手角期根论运农指几九区强放决西被干做必战先回则任取据处队南给色光门即保治北造百规热领七海口东导器压志世金增争济阶油思术极交受联什认六共权收证改清己美再采转更单风切打白教速花带安场身车例真务具万每目至达走积示议声报斗完类八离华名确才科张信马节话米整空元况今集温传土许步群广石记需段研界拉林律叫且究观越织装影算低持音众书布复容儿须际商非验连断深难近矿千周委素技备半办青省列习响约支般史感劳便团往酸历市克何除消构府称太准精值号率族维划选标写存候毛亲快效斯院查江型眼王按格养易置派层片始却专状育厂京识适属圆包火住调满县局照参红细引听该铁价严龙飞';

      for (final c in fallback.split('')) {
        if (pool.length >= 6) break;
        if (answerSet.add(c)) pool.add(c);
      }
    }
    pool.shuffle(_random);

    return Question(
      kind: QuestionKind.idiomBlank,
      poem: entry,
      prompt: '点选字块，补全这个成语',
      focus: '$before□$after',
      key: '${entry.id}|idiomBlank|$blankIndex',
      blankBefore: before,
      blankAfter: after,
      answerChars: <String>[answerChar],
      charPool: pool,
    );
  }

  /// 看释义选成语：题干是这条成语的释义（`lines` 首行），选项是四条成语。
  ///
  /// 干扰项必须排除「释义里提到了它」的成语——题库里有几条释义直接引用了
  /// 别的成语（如「专心致志」释为「形容一心一意，聚精会神」），若把被引用的
  /// 那条当干扰项，一道题就有两个说得通的答案。
  Question? _idiomMeaning(Poem entry, int optionCount, _Bias bias) {
    final meaning = _idiomMeaningOf(entry);
    if (meaning == null) return null;
    final need = optionCount - 1;

    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) =>
          p.id == entry.id ||
          // 本条的释义提到了它 → 它也算正确答案，不能当干扰项。
          meaning.contains(p.title) ||
          // 它的释义提到了本条 → 两条意思相近，同样会歧义。
          (_idiomMeaningOf(p)?.contains(entry.title) ?? false),
      pool: (p) => <String>[p.title],
      bias: bias,
      // 干扰项取同类别（寓言故事 / 自然景物……），比跨类别更容易混。
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.title, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.idiomMeaning,
      poem: entry,
      prompt: '这个意思说的是哪个成语？',
      focus: meaning,
      key: '${entry.id}|idiomMeaning',
      options: options,
      answerIndex: options.indexOf(entry.title),
    );
  }

  /// 看拼音选成语：题干是拼音串，选项是四条成语。
  ///
  /// 干扰项排除同音成语（题库目前拼音全唯一，但加条目时可能撞音），
  /// 否则会出现两个都读对的选项。
  Question? _idiomPinyin(Poem entry, int optionCount, _Bias bias) {
    if (entry.author.trim().isEmpty) return null;
    final need = optionCount - 1;

    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) => p.id == entry.id || p.author == entry.author,
      pool: (p) => p.author.trim().isEmpty ? const <String>[] : <String>[p.title],
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.title, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.idiomPinyin,
      poem: entry,
      prompt: '这个读音是哪个成语？',
      focus: entry.author,
      key: '${entry.id}|idiomPinyin',
      options: options,
      answerIndex: options.indexOf(entry.title),
    );
  }

  /// 成语释义：取 `lines` 首行，空则视为无法出「知词义」题。
  String? _idiomMeaningOf(Poem p) {
    if (p.lines.isEmpty) return null;
    final s = p.lines.first.trim();
    return s.isEmpty ? null : s;
  }

  /// 文学常识：题干是一段描述（如「号青莲居士，被称为诗仙」），
  /// 四个选项是答案（人名/作品名/术语），选出对应项。
  ///
  /// 干扰项按 `author`（答案）排除：同一条答案不能当干扰项，否则选项里
  /// 会有两个正确答案（如「诗仙」与「青莲居士」的答案都是李白）。
  Question? _literaturePick(Poem entry, int optionCount, _Bias bias) {
    if (entry.author.trim().isEmpty) return null;
    if (entry.lines.isEmpty || entry.lines.first.trim().isEmpty) return null;
    final need = optionCount - 1;

    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) => p.id == entry.id || p.author == entry.author,
      pool: (p) => p.author.trim().isEmpty ? const <String>[] : <String>[p.author],
      bias: bias,
      // 干扰项取同分组（同是「字号」「并称」），比跨组更像。
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.author, ...distractors]..shuffle(_random);
    final note = entry.lines.length > 1 ? entry.lines[1].trim() : '';
    return Question(
      kind: QuestionKind.literaturePick,
      poem: entry,
      prompt: '选一选，这是谁或什么？',
      focus: entry.lines.first.trim(),
      key: '${entry.id}|literature',
      options: options,
      answerIndex: options.indexOf(entry.author),
      note: note,
    );
  }

  /// 歇后语：给前半（「外甥打灯笼」），选出后半（「照旧（舅）」）。
  ///
  /// 干扰项按 `author`（后半）排除：题库保证后半唯一，这里再兜一层，
  /// 避免选项里出现两个正确答案。同分组（同为谐音、故事）更像。
  Question? _xiehouyuLink(Poem entry, int optionCount, _Bias bias) {
    if (entry.title.trim().isEmpty || entry.author.trim().isEmpty) return null;
    final need = optionCount - 1;

    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) => p.id == entry.id || p.author == entry.author,
      pool: (p) => p.author.trim().isEmpty ? const <String>[] : <String>[p.author],
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.author, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.xiehouyuLink,
      poem: entry,
      prompt: '这句歇后语的后半句是？',
      focus: entry.title,
      key: '${entry.id}|xiehouyu',
      options: options,
      answerIndex: options.indexOf(entry.author),
      note: entry.lines.isEmpty ? '' : entry.lines.first.trim(),
    );
  }

  /// 错别字/形近字：给语境（「作战计划已经（）完毕」），选出正确词形。
  ///
  /// `Poem.author` 是本题的错写（多个用 `|` 连接）——这是真正的陷阱选项，
  /// 必须留在选项里。其余干扰项从**别的条目**的正确词取（排除同词），
  /// 让选项恰好 4 个且不串义。分辨提示放 note。
  Question? _typoCorrect(Poem entry, int optionCount, _Bias bias) {
    if (entry.title.trim().isEmpty) return null;
    if (entry.lines.isEmpty || entry.lines.first.trim().isEmpty) return null;

    // 本条错写作为首选干扰项（真陷阱）。
    final wrongs = entry.author
        .split('|')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && s != entry.title)
        .toList();
    final options = <String>[entry.title];

    for (final w in wrongs) {
      if (options.length > optionCount) break;
      if (!options.contains(w)) options.add(w);
    }

    // 用别的条目正确词补齐到 optionCount。
    final remaining = optionCount - options.length;
    if (remaining > 0) {
      final fillers = _pickFromOthers(
        exclude: entry,
        count: remaining,
        // 排除与已选选项相同的词，避免重复。
        excludePoem: (p) =>
            p.id == entry.id ||
            p.title == entry.title ||
            options.contains(p.title),
        pool: (p) => p.title.trim().isEmpty ? const <String>[] : <String>[p.title],
        bias: bias,
        preferGroup: (p) => p.dynasty == entry.dynasty,
      );
      if (fillers.length < remaining) return null;
      options.addAll(fillers);
    }

    if (options.length < max(2, optionCount)) return null;
    options.shuffle(_random);
    final note = entry.lines.length > 1 ? entry.lines[1].trim() : '';
    return Question(
      kind: QuestionKind.typoCorrect,
      poem: entry,
      prompt: '选出正确的写法',
      focus: entry.lines.first.trim(),
      key: '${entry.id}|typo',
      options: options,
      answerIndex: options.indexOf(entry.title),
      note: note,
    );
  }

  /// 解释文言词：给例句（目标词用〈〉标出），选出该词在本句中的意思。
  ///
  /// 一词多义靠例句锚定，答案（该句语境下的释义）唯一。干扰项是别的释义，
  /// 排除相同释义，避免两条义项相同而出现两个正确答案。
  Question? _wenyanMeaning(Poem entry, int optionCount, _Bias bias) {
    if (entry.author.trim().isEmpty) return null;
    if (entry.lines.isEmpty || entry.lines.first.trim().isEmpty) return null;
    final need = optionCount - 1;

    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) => p.id == entry.id || p.author == entry.author,
      pool: (p) => p.author.trim().isEmpty ? const <String>[] : <String>[p.author],
      bias: bias,
      // 干扰项取同虚实类别（同为虚词/实词），更像。
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.author, ...distractors]..shuffle(_random);
    final note = entry.lines.length > 1 ? entry.lines[1].trim() : '';
    return Question(
      kind: QuestionKind.wenyanMeaning,
      poem: entry,
      prompt: '加〈〉的词在这句里是什么意思？',
      focus: entry.lines.first.trim(),
      key: '${entry.id}|wenyan',
      options: options,
      answerIndex: options.indexOf(entry.author),
      note: note,
    );
  }

  // ── 词语题型（同义 / 反义）───────────────────────────────
  //
  // 词库里一条 Poem = 一个「词 → 关系词」：`title` 是词条，`author` 是关系词，
  // `dynasty` 是关系类型（同义词/反义词），`lines` 是例句。
  // 题干给词条，问它的同义词/反义词；正确答案就是本条的 `author`。
  //
  // 干扰项最容易出错：必须排除该词**全部**同义词（同义题）或反义词（反义题），
  // 否则选项里会混进第二个说得通的答案。生成器已把闭包写进
  // `kWordSynonyms`/`kWordAntonyms`，这里直接查表（见 _wordRelation）。

  Question? _wordRelation(
    Poem entry,
    QuestionKind kind,
    int optionCount,
    _Bias bias,
  ) {
    final relation = kind == QuestionKind.synonymOf ? '同义词' : '反义词';
    // 本条就是被问的「词条 → 关系词」，关系类型必须吻合。
    if (entry.dynasty != relation || entry.author.trim().isEmpty) return null;

    final word = entry.title;
    final answer = entry.author.trim();
    final need = optionCount - 1;

    // 排除集：同义题排除该词的全部同义词，反义题排除全部反义词。
    // 用生成器算好的闭包 map——它含传递关系（如「快乐」的同义词还有「愉快」），
    // 只靠题库里人工挑的几条关系对会漏，干扰项里就会混进第二个正确答案。
    final closure = kind == QuestionKind.synonymOf
        ? kWordSynonyms
        : kWordAntonyms;
    final excluded = <String>{
      answer,
      word,
      ...closure[word] ?? const <String>[],
    };

    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) => excluded.contains(p.author.trim()),
      pool: (p) => <String>[p.author.trim()],
      bias: bias,
      // 优先取同年级的词，干扰项更贴近孩子的认知水平。
      preferGroup: (p) => p.grade == entry.grade,
    );
    if (distractors.length < need) return null;

    final options = <String>[answer, ...distractors]..shuffle(_random);
    return Question(
      kind: kind,
      poem: entry,
      prompt: kind == QuestionKind.synonymOf ? '下面哪个词和它意思相近？' : '下面哪个词和它意思相反？',
      focus: word,
      key: '${entry.id}|${kind.name}',
      options: options,
      answerIndex: options.indexOf(answer),
      note: '',
    );
  }

  String? _randomLine(Poem poem) {
    final candidates = poem.lines.where((l) => _plain(l).length >= _minLineLength).toList();
    if (candidates.isEmpty) return null;
    return candidates[_random.nextInt(candidates.length)];
  }

  // ── 英语题型 ─────────────────────────────────────────
  //
  // 英语与其他科目最大的不同是「输入通道以听为主」：题目本身可以是纯音频，
  // 屏幕只给作答选项。所以这几类题的 [Question.focus] 允许为空，
  // 答题页据此渲染成「只显示喇叭按钮」。

  /// 听音选词：播放单词音频，从四个英文词里选出听到的那个。
  ///
  /// 干扰项优先取**同主题**的词（都是动物/颜色），比跨主题的更容易混。
  Question? _englishListen(Poem entry, int optionCount, _Bias bias) {
    if (!_isEnglishWord(entry)) return null;
    final need = optionCount - 1;
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      // 必须排除单字母条目：字母也是纯小写英文，混进来就成了「听 cat 选 H」。
      excludePoem: (p) =>
          p.id == entry.id ||
          p.title == entry.title ||
          _isEnglishLetter(p) ||
          !_isEnglishWord(p),
      pool: (p) => _isEnglishWord(p) ? <String>[p.title] : const <String>[],
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
      fillGroupFirst: true,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.title, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.englishListen,
      poem: entry,
      prompt: '听一听，是哪个词？',
      // 题干留空：先听后选，屏幕上不出现答案。
      focus: '',
      key: '${entry.id}|enListen',
      options: options,
      answerIndex: options.indexOf(entry.title),
    );
  }

  /// 认词义：给英文词，选出中文意思。
  Question? _englishMeaning(Poem entry, int optionCount, _Bias bias) {
    if (!_isEnglishWord(entry)) return null;
    final need = optionCount - 1;
    // 中文释义可能重复（family 的释义就是「家人」，和 mom/dad 的组名同字），
    // 必须排除相同释义，否则选项里会出现两个正确答案。
    // 也要排除字母条目：它的 author 是单个小写字母，混进来会变成「b」这种选项。
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) =>
          p.id == entry.id ||
          p.author == entry.author ||
          _isEnglishLetter(p) ||
          !_isEnglishWord(p),
      pool: (p) => _isEnglishWord(p) ? <String>[p.author] : const <String>[],
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.author, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.englishMeaning,
      poem: entry,
      prompt: '这个单词是什么意思？',
      focus: entry.title,
      key: '${entry.id}|enMeaning',
      options: options,
      answerIndex: options.indexOf(entry.author),
    );
  }

  /// 大小写配对：给大写字母，选出对应小写。
  Question? _englishCase(Poem entry, int optionCount, _Bias bias) {
    if (!_isEnglishLetter(entry)) return null;
    final need = optionCount - 1;
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) => p.id == entry.id || p.author == entry.author,
      pool: (p) => _isEnglishLetter(p) ? <String>[p.author] : const <String>[],
      bias: bias,
      // 元音字母优先配元音字母，混在一起更像真的在认大小写。
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.author, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.englishCase,
      poem: entry,
      prompt: '这个大写字母的小写是哪个？',
      focus: entry.title,
      key: '${entry.id}|enCase',
      options: options,
      answerIndex: options.indexOf(entry.author),
    );
  }

  /// 拼单词：挖掉单词里的一个字母，从字母池里选。
  ///
  /// 挖空位置避开首字母——首字母是孩子最先记住的，挖它等于送分；
  /// 也避开连续重复字母（如 `bee` 的 ee），否则两个 e 都能填，答案不唯一。
  Question? _englishSpell(Poem entry) {
    if (!_isEnglishWord(entry)) return null;
    final letters = entry.title.split('');
    if (letters.length < 3) return null;

    final candidates = <int>[
      for (var i = 1; i < letters.length; i++)
        // 与相邻字母不同的位置才挖，保证答案唯一。
        if (letters[i] != letters[i - 1] &&
            (i + 1 >= letters.length || letters[i] != letters[i + 1]))
          i,
    ];
    if (candidates.isEmpty) return null;
    final idx = candidates[_random.nextInt(candidates.length)];
    final answer = letters[idx];

    final before = letters.sublist(0, idx).join();
    final after = letters.sublist(idx + 1).join();

    // 字池：答案 + 本词其它字母 + 常见字母干扰，全部去重。
    final pool = <String>[answer];
    final seen = <String>{answer};
    for (final c in letters) {
      if (pool.length >= 5) break;
      if (seen.add(c)) pool.add(c);
    }
    // 干扰字母从别的词里取，且不能是答案，否则会出现两个正确选项。
    final others = poems
        .where((p) => p.id != entry.id && _isEnglishWord(p))
        .expand((p) => p.title.split(''))
        .where((c) => !seen.contains(c))
        .toList()
      ..shuffle(_random);
    for (final c in others) {
      if (pool.length >= 5) break;
      if (seen.add(c)) pool.add(c);
    }
    pool.shuffle(_random);

    return Question(
      kind: QuestionKind.englishSpell,
      poem: entry,
      prompt: '补上缺的字母',
      focus: '$before${'□'}$after',
      key: '${entry.id}|enSpell|$idx',
      blankBefore: before,
      blankAfter: after,
      answerChars: <String>[answer],
      charPool: pool,
    );
  }

  /// 听句选义：播放句子音频，选出对应的中文意思。
  Question? _englishSentence(Poem entry, int optionCount, _Bias bias) {
    if (!_isEnglishSentence(entry)) return null;
    final need = optionCount - 1;
    final distractors = _pickFromOthers(
      exclude: entry,
      count: need,
      excludePoem: (p) =>
          p.id == entry.id || p.author == entry.author || !_isEnglishSentence(p),
      pool: (p) => _isEnglishSentence(p) ? <String>[p.author] : const <String>[],
      bias: bias,
      preferGroup: (p) => p.dynasty == entry.dynasty,
    );
    if (distractors.length < need) return null;

    final options = <String>[entry.author, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.englishSentence,
      poem: entry,
      prompt: '听一听，这句话是什么意思？',
      // 同上：先听后选，题干不露英文原句。
      focus: '',
      key: '${entry.id}|enSentence',
      options: options,
      answerIndex: options.indexOf(entry.author),
    );
  }

  /// 听音打字：播放单词/句子音频，键盘输入听到的内容；判定走容错纯函数
  /// （见 `english_answer.dart`），提示给首字母 + 下划线。
  Question? _englishDictation(Poem entry) {
    final word = _isEnglishWord(entry);
    final sentence = _isEnglishSentence(entry);
    // 纯时间短语（如 One o'clock）走听写；普通数字走英文互转选择题。
    final timePhrase = _isEnglishNumber(entry) && entry.dynasty == '时刻';
    if (!word && !sentence && !timePhrase) return null;
    return Question(
      kind: QuestionKind.englishDictation,
      poem: entry,
      prompt: word ? '听一听，把单词写下来' : '听一听，把听到的内容写下来',
      focus: '',
      key: '${entry.id}|enDictation',
      typedAnswer: entry.title,
      hint: _dictationHint(entry.title),
    );
  }

  static String _dictationHint(String text) {
    final words = text
        .replaceAll(RegExp(r"[^A-Za-z ]+"), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    return words
        .map((w) => w.length <= 1
            ? w
            : '${w[0]}${List<String>.filled(w.length - 1, '_').map((_) => ' _').join()}')
        .join('   ');
  }

  /// 数字/时刻互转：数字 → 英文说法，或英文说法 → 数字/时刻。
  Question? _englishNumber(Poem entry, int optionCount, _Bias bias) {
    if (!_isEnglishNumber(entry)) return null;
    final need = optionCount - 1;
    final digitsToEnglish = _random.nextBool();
    final answer = digitsToEnglish ? entry.title : entry.author;
    String valueOf(Poem p) => digitsToEnglish ? p.title : p.author;

    final candidates = poems
        .where((p) => p.id != entry.id && _isEnglishNumber(p))
        .toList();
    if (!digitsToEnglish) {
      // 数字选项按数值/时刻接近程度排，干扰项更像真的（20 的邻居 12/30 比 1000 更有迷惑性）。
      final target = _numberValue(entry.author);
      if (target != null) {
        int dist(Poem p) => ((_numberValue(p.author) ?? target) - target).abs();
        candidates.sort((a, b) => dist(a).compareTo(dist(b)));
      }
    } else {
      candidates.shuffle(_random);
    }

    final distractors = <String>[];
    final seen = <String>{answer};
    for (final p in candidates) {
      final v = valueOf(p);
      if (seen.add(v)) distractors.add(v);
      if (distractors.length >= need) break;
    }
    if (distractors.length < need) return null;

    final options = <String>[answer, ...distractors]..shuffle(_random);
    // 提示：数字→英文给词数；英文→数字给位数或「几点几分」。
    final String hint;
    if (digitsToEnglish) {
      final n = entry.title.trim().split(RegExp(r'\s+')).length;
      hint = '$n 个词';
    } else if (entry.author.contains(':')) {
      hint = '几点几分（按 时:分 写）';
    } else {
      hint = '${entry.author.length} 位数';
    }
    return Question(
      kind: QuestionKind.englishNumber,
      poem: entry,
      prompt: digitsToEnglish
          ? '这个数字用英语怎么说？（$hint）'
          : '这个英文表示什么数字或时间？（$hint）',
      focus: digitsToEnglish ? entry.author : entry.title,
      key: '${entry.id}|enNumber|${digitsToEnglish ? 'd2e' : 'e2d'}',
      options: options,
      answerIndex: options.indexOf(answer),
    );
  }

  static int? _numberValue(String digits) {
    if (digits.contains(':')) {
      final parts = digits.split(':');
      if (parts.length != 2) return null;
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h == null || m == null) return null;
      return h * 60 + m;
    }
    return int.tryParse(digits);
  }

  /// 听音辨字母组合：播放例词，选出它含的目标字母组合。
  /// 干扰项不能在该词里出现，否则那个组合也说得通。
  Question? _phonicsSound(Poem entry, int optionCount, _Bias bias) {
    if (!_isPhonicsEntry(entry)) return null;
    final need = optionCount - 1;
    final word = entry.lines.first.toLowerCase();
    final answer = entry.title;

    final distractors = <String>[];
    final seen = <String>{answer};
    final others = poems
        .where((p) => p.id != entry.id && _isPhonicsEntry(p))
        .toList()
      ..shuffle(_random);
    for (final p in others) {
      final g = p.title;
      // 同音素的条目也是正确答案（c/k/ck 都发 /k/、ai/ay 都发 /eɪ/），不能当干扰项。
      if (p.author == entry.author) continue;
      if (!seen.add(g)) continue;
      if (word.contains(g.toLowerCase())) continue;
      distractors.add(g);
      if (distractors.length >= need) break;
    }
    if (distractors.length < need) return null;

    final options = <String>[answer, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.phonicsSound,
      poem: entry,
      prompt: '听一听，选出发这个音的字母组合',
      focus: '',
      key: '${entry.id}|phSound',
      options: options,
      answerIndex: options.indexOf(answer),
      note: '${entry.title} ${entry.author} · ${entry.lines.first} ${entry.lines[1]}',
    );
  }

  /// 拼读合成：把例词按字母组合切块（如 `sh · i · p`），选出正确的整词。
  Question? _phonicsBlend(Poem entry, int optionCount, _Bias bias) {
    if (!_isPhonicsEntry(entry)) return null;
    final need = optionCount - 1;
    final word = entry.lines.first;
    // 例词与字母组合完全相同（如 ear）时切块就等于答案，出不了题。
    if (word.toLowerCase() == entry.title.toLowerCase()) return null;
    final answer = word;
    final focus = _blendChunks(word, entry.title);

    final others = poems
        .where((p) => p.id != entry.id && _isPhonicsEntry(p))
        .toList()
      ..sort((a, b) => (a.lines.first.length - word.length)
          .abs()
          .compareTo((b.lines.first.length - word.length).abs()));
    final window = others.take(need * 4).toList()..shuffle(_random);

    final distractors = <String>[];
    final seen = <String>{answer.toLowerCase()};
    for (final p in window) {
      final w = p.lines.first;
      if (seen.add(w.toLowerCase())) distractors.add(w);
      if (distractors.length >= need) break;
    }
    if (distractors.length < need) return null;

    final options = <String>[answer, ...distractors]..shuffle(_random);
    return Question(
      kind: QuestionKind.phonicsBlend,
      poem: entry,
      prompt: '拼一拼，选出正确的单词',
      focus: focus,
      key: '${entry.id}|phBlend',
      options: options,
      answerIndex: options.indexOf(answer),
      note: '${entry.title} ${entry.author} · ${entry.lines.first} ${entry.lines[1]}',
    );
  }

  static String _blendChunks(String word, String grapheme) {
    final lowerWord = word.toLowerCase();
    final lowerG = grapheme.toLowerCase();
    final chunks = <String>[];
    var i = 0;
    var matched = false;
    while (i < lowerWord.length) {
      if (!matched && lowerWord.startsWith(lowerG, i)) {
        chunks.add(word.substring(i, i + lowerG.length));
        i += lowerG.length;
        matched = true;
      } else {
        chunks.add(word.substring(i, i + 1));
        i += 1;
      }
    }
    return chunks.join(' · ');
  }

  /// 英语字母条目：`author` 是单个小写字母。
  static bool _isEnglishLetter(Poem p) =>
      p.author.length == 1 && RegExp(r'^[a-z]$').hasMatch(p.author);

  /// 英语单词条目：`title` 是纯小写英文词（不是句子）。
  static bool _isEnglishWord(Poem p) =>
      RegExp(r'^[a-z]+$').hasMatch(p.title) &&
      p.author.isNotEmpty &&
      !_isEnglishNumber(p);

  /// 英语句子条目：`title` 含空格或标点，是一整句（含常用短语）。
  static bool _isEnglishSentence(Poem p) =>
      p.title.contains(' ') && RegExp(r'^[A-Za-z].*[.?!]$').hasMatch(p.title);

  /// 数字/时刻条目：`dynasty` 是数字或时刻分组，`author` 是数字/时刻串。
  static bool _isEnglishNumber(Poem p) =>
      (p.dynasty == '数字' || p.dynasty == '时刻') &&
      RegExp(r'^[0-9:]+$').hasMatch(p.author);

  /// 拼读条目：`dynasty` 是阶段（第1阶~第4阶）。
  static bool _isPhonicsEntry(Poem p) =>
      RegExp(r'^第[1-4]阶$').hasMatch(p.dynasty) && p.lines.length >= 2;

  /// 从其他诗里收集干扰项。
  ///
  /// [excludePoem] 决定哪些诗不参与（默认排除当前这首）。作者题必须排除同作者的诗，
  /// 标题题必须排除同名的诗，否则干扰项会和正确答案重复。
  ///
  /// [numericHint] 不为空时把候选当数字，按与它的接近程度排序，让干扰项贴着正确答案
  /// （如 7 的邻居 5、6、8），孩子不会被一眼排除的离谱数字带偏。
  /// [excludeText] 是必须排除的文本，用于挡住「和正确答案字面相同」的干扰项。
  ///
  /// [bias.sameGroup] 时优先取 [preferGroup] 命中的条目（更接近/更易混淆）；[bias.far]
  /// 时从较远的一端取，干扰项更容易排除。
  List<String> _pickFromOthers({
    required Poem exclude,
    required int count,
    required Iterable<String> Function(Poem) pool,
    int? lengthHint,
    bool Function(Poem)? excludePoem,
    int? numericHint,
    String? excludeText,
    _Bias bias = const _Bias(),
    bool Function(Poem)? preferGroup,
    bool fillGroupFirst = false,
  }) {
    final skip = excludePoem ?? (p) => p.id == exclude.id;

    final candidates = <_Candidate>[];
    for (final p in poems) {
      if (skip(p)) continue;
      final sameGroup = preferGroup?.call(p) ?? false;
      for (final s in pool(p)) {
        final trimmed = s.trim();
        if (trimmed.isEmpty || trimmed == excludeText) continue;
        final int distance;
        if (numericHint != null) {
          final n = int.tryParse(trimmed);
          if (n == null) continue;
          distance = (n - numericHint).abs();
        } else {
          distance = lengthHint == null ? 0 : (trimmed.length - lengthHint).abs();
        }
        candidates.add(_Candidate(trimmed, distance, sameGroup: sameGroup));
      }
    }

    // 先按「组内优先」与距离排序、再去重、最后截窗口。顺序不能反：算式题里同一个
    // 得数会被几十条算式共用，先截窗口会让去重后只剩一两条。
    candidates.sort((a, b) {
      if (bias.sameGroup) {
        final g = (b.sameGroup ? 1 : 0).compareTo(a.sameGroup ? 1 : 0);
        if (g != 0) return g;
      }
      return a.distance.compareTo(b.distance);
    });
    final distinct = <String>[];
    final seen = <String>{};
    for (final c in candidates) {
      if (seen.add(c.text)) distinct.add(c.text);
    }

    // 英语听音题要求干扰项尽量全取同主题（同是动物/颜色才容易混）。
    // 排序 + 截窗口做不到这点：窗口里同组只占前几条，shuffle 后就被稀释了
    // （实测同主题占比只有 44%，而按主题词数其实 100% 可行）。
    // 所以这里改成「先取满同组，再补其它」。
    if (bias.sameGroup && fillGroupFirst) {
      // 不能复用上面的 `seen`：它已被去重循环填满，再 add 全部返回 false，
      // 会让干扰项一个都取不到。用独立集合重新去重。
      final same = <String>[];
      final other = <String>[];
      final taken = <String>{};
      for (final c in candidates) {
        if (taken.add(c.text)) {
          (c.sameGroup ? same : other).add(c.text);
        }
      }
      // candidates 已按距离排过序，两组各自保持这个顺序再打乱。
      return (<String>[...same]..shuffle(_random))
          .followedBy(<String>[...other]..shuffle(_random))
          .take(count)
          .toList();
    }

    // 轻松策略取较远的一端（更容易一眼排除），否则取距离最近的一端再随机。
    final limit = min(distinct.length, count * 4);
    final List<String> window;
    if (bias.far && distinct.length > count) {
      window = distinct.skip(distinct.length - limit).toList()..shuffle(_random);
    } else {
      window = distinct.take(limit).toList()..shuffle(_random);
    }
    return window.take(count).toList();
  }

  /// 去掉标点与，只留文字，用于计算长度、挖空与字池。
  static String _plain(String line) =>
      line.replaceAll(RegExp(r'[，。？！、；：“”‘’《》〈〉（）、,.!?;:\s]'), '');
}

/// 干扰项偏好：轻松取更远、更好排除；挑战优先同组、更易混淆。
class _Bias {
  const _Bias({this.far = false, this.sameGroup = false});
  final bool far;
  final bool sameGroup;
}

class _Candidate {
  const _Candidate(this.text, this.distance, {this.sameGroup = false});
  final String text;
  final int distance;
  final bool sameGroup;
}