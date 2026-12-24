import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:poem_quiz/data/english.dart';
import 'package:poem_quiz/data/english_answer.dart';
import 'package:poem_quiz/data/english_audio.dart';
import 'package:poem_quiz/data/phonics.dart';
import 'package:poem_quiz/data/quiz_engine.dart';
import 'package:poem_quiz/data/topics.dart';
import 'package:poem_quiz/models/question.dart';
import 'package:poem_quiz/widgets/english_art.dart';
import 'package:poem_quiz/widgets/english_speech.dart';

QuizEngine englishEngine(int seed) =>
    QuizEngine(poems: kEnglish, random: Random(seed));

/// 全部年级等权，测试不关心学龄分层。
Map<int, double> allGrades() => <int, double>{for (final e in kEnglish) e.grade: 1.0};

void main() {
  group('英语题库', () {
    test('26 个字母，大小写配对', () {
      expect(kEnglishLetters.length, 26);
      final uppers = kEnglishLetters.map((e) => e.title).toSet();
      expect(uppers.length, 26, reason: '大写字母有重复');
      for (final e in kEnglishLetters) {
        expect(e.author, e.title.toLowerCase(), reason: '${e.title} 的小写不对');
        expect(e.lines.length, greaterThanOrEqualTo(2), reason: '${e.title} 缺音标或例词');
      }
    });

    test('字母分元音/辅音两组，5 个元音', () {
      final vowels = kEnglishLetters.where((e) => e.dynasty == '元音字母');
      expect(vowels.length, 5);
      expect(vowels.map((e) => e.title).toSet(), <String>{'A', 'E', 'I', 'O', 'U'});
      expect(
        kEnglishLetters.where((e) => e.dynasty == '辅音字母').length,
        21,
      );
    });

    test('字母例词互不重复（否则音频文件名会撞车）', () {
      final examples = kEnglishLetters.map((e) => e.lines.last).toList();
      expect(examples.toSet().length, examples.length,
          reason: '例词重复会让两条字母共用一个音频文件');
    });

    test('每个单词都有中文释义与例句，且例句含该词', () {
      for (final e in kEnglishWords) {
        expect(e.author, isNotEmpty, reason: '${e.title} 缺中文释义');
        expect(e.lines.length, 2, reason: '${e.title} 应有英文例句与中文翻译');
        final sentence = e.lines.first.toLowerCase();
        final stem = e.title.length > 3 ? e.title.substring(0, e.title.length - 1) : e.title;
        expect(sentence.contains(stem), isTrue,
            reason: '${e.title} 的例句里没有它：${e.lines.first}');
      }
    });

    test('单词全小写、id 唯一', () {
      final ids = kEnglish.map((e) => e.id).toList();
      expect(ids.toSet().length, ids.length, reason: '条目 id 重复');
      for (final e in kEnglishWords) {
        expect(e.title, e.title.toLowerCase(), reason: '单词应全小写：${e.title}');
      }
    });

    test('句子条目的文本与音频下标表一致', () {
      expect(kEnglishSentences.length, kEnglishSentenceTexts.length,
          reason: '句子音频按位置命名，两处数量必须一致');
      for (var i = 0; i < kEnglishSentences.length; i++) {
        expect(kEnglishSentences[i].title, kEnglishSentenceTexts[i],
            reason: '第 $i 句与音频下标表不一致');
      }
    });

    test('英语科目只出英语题型', () {
      expect(kEnglishTopic.kinds, <QuestionKind>{
        QuestionKind.englishListen,
        QuestionKind.englishMeaning,
        QuestionKind.englishCase,
        QuestionKind.englishSpell,
        QuestionKind.englishSentence,
        QuestionKind.englishDictation,
        QuestionKind.englishNumber,
      });
      for (final k in kEnglishTopic.kinds) {
        expect(isEnglishKind(k), isTrue);
      }
      expect(kEnglishTopic.kinds.contains(QuestionKind.blank), isFalse);
    });

    test('数字与时刻条目：id 唯一、数字形式唯一、每档有题', () {
      expect(kEnglishNumbers, isNotEmpty);
      final ids = kEnglishNumbers.map((e) => e.id).toSet();
      expect(ids.length, kEnglishNumbers.length, reason: '数字条目 id 重复');
      final digits = kEnglishNumbers.map((e) => e.author).toSet();
      expect(digits.length, kEnglishNumbers.length, reason: '数字形式重复');
      final grades = kEnglishNumbers.map((e) => e.grade).toSet();
      for (final g in <int>[1, 2, 3]) {
        expect(grades.contains(g), isTrue, reason: '数字题库缺少 $g 年级');
      }
      for (final e in kEnglishNumbers) {
        expect(e.dynasty == '数字' || e.dynasty == '时刻', isTrue,
            reason: '${e.title} 分组不对：${e.dynasty}');
        expect(RegExp(r'^[0-9:]+$').hasMatch(e.author), isTrue,
            reason: '${e.title} 的 author 应是数字形式：${e.author}');
        expect(e.lines, isNotEmpty, reason: '${e.title} 缺中文释义');
      }
    });

    test('常用短语已追加到句子末尾且与已有句子不重复', () {
      final texts = kEnglishSentences.map((e) => e.title).toList();
      expect(texts.toSet().length, texts.length, reason: '句子/短语重复');
      final phraseThemes = kEnglishSentences.map((e) => e.dynasty).toSet();
      for (final t in <String>['出行', '点餐', '沟通', '社交']) {
        expect(phraseThemes.contains(t), isTrue, reason: '缺少「$t」类短语');
      }
      // 新增只能追加：原有 47 句的位置不能被挤动（音频键按下标绑定）。
      expect(kEnglishSentences.length, greaterThan(47));
      expect(kEnglishSentenceTexts[0], 'I like apples.');
      expect(kEnglishSentenceTexts[13], 'Thank you.');
      expect(kEnglishSentenceTexts[46], 'How many?');
    });

    test('拼读题库：id 唯一、例词唯一、每阶有题、有中文释义', () {
      expect(kPhonics, isNotEmpty);
      final ids = kPhonics.map((e) => e.id).toSet();
      expect(ids.length, kPhonics.length, reason: '拼读条目 id 重复');
      final words = kPhonics.map((e) => e.lines.first).toSet();
      expect(words.length, kPhonics.length, reason: '拼读例词重复会撞音频文件名');
      final phases = kPhonics.map((e) => e.dynasty).toSet();
      for (final p in <String>['第1阶', '第2阶', '第3阶', '第4阶']) {
        expect(phases.contains(p), isTrue, reason: '拼读缺少 $p');
      }
      for (final e in kPhonics) {
        expect(e.author.startsWith('/'), isTrue, reason: '${e.title} 缺音素');
        expect(e.lines.length, 2, reason: '${e.title} 应有例词与中文');
        expect(e.lines.first, isNotEmpty);
        expect(e.lines.last, isNotEmpty);
      }
    });

    test('每个单词都配了插画', () {
      for (final e in kEnglishWords) {
        expect(hasEnglishArt(e.title), isTrue, reason: '${e.title} 没有插画');
      }
    });

    test('一年级有日常用语与问候句，低龄优先', () {
      final g1 = kEnglishSentences.where((s) => s.grade == 1).toList();
      expect(g1.length, greaterThanOrEqualTo(20),
          reason: '一年级句子池太小，听句选义出不来：${g1.length} 条');

      // 低龄该先学的是问候与课堂指令，不是语法结构。
      final themes = g1.map((s) => s.dynasty).toSet();
      for (final t in <String>['问候', '礼貌', '指令']) {
        expect(themes.contains(t), isTrue, reason: '一年级缺少「$t」类句子');
      }

      // 具体句式抽查：这些是一年级最先要用到的。
      final texts = g1.map((s) => s.title).toSet();
      for (final t in <String>[
        'Hello!',
        'Goodbye!',
        'Thank you very much.',
        'Sit down.',
        'I am hungry.',
        'What is this?',
      ]) {
        expect(texts.contains(t), isTrue, reason: '一年级缺少「$t」');
      }
    });

    test('一年级能出满听句选义', () {
      // 曾经一年级句子池为空，这类题在一年级一道都出不来。
      final engine = englishEngine(41);
      var produced = 0;
      for (var round = 0; round < 8; round++) {
        produced += engine.generate(
          count: 6,
          kinds: <QuestionKind>{QuestionKind.englishSentence},
          gradeWeights: const <int, double>{1: 1.0},
        ).length;
      }
      expect(produced, greaterThan(0), reason: '一年级听句选义一道都出不来');
    });
  });

  group('英语出题', () {
    test('五类题型都能出满一局', () {
      for (final kind in kEnglishTopic.kinds) {
        final engine = englishEngine(5);
        var produced = 0;
        for (var round = 0; round < 8; round++) {
          produced += engine.generate(
            count: 6,
            kinds: <QuestionKind>{kind},
            gradeWeights: allGrades(),
          ).length;
        }
        expect(produced, greaterThan(0), reason: '$kind 一道题都出不来');
      }
    });

    test('听音选词：题干留空，选项是英文词，答案唯一', () {
      final engine = englishEngine(9);
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 8,
          kinds: <QuestionKind>{QuestionKind.englishListen},
          gradeWeights: allGrades(),
        )) {
          expect(q.focus, isEmpty, reason: '听音题不能把答案写在题干里');
          expect(q.options.toSet().length, q.options.length, reason: '选项重复：${q.options}');
          expect(q.answerText, q.poem.title);
          // 选项必须都是英文词，不能混进句子。
          for (final o in q.options) {
            expect(RegExp(r'^[a-z]+$').hasMatch(o), isTrue, reason: '干扰项不是单词：$o');
          }
        }
      }
    });

    test('听音选词：干扰项优先同主题', () {
      final engine = englishEngine(17);
      var sameTheme = 0;
      var total = 0;
      for (var round = 0; round < 30; round++) {
        for (final q in engine.generate(
          count: 6,
          kinds: <QuestionKind>{QuestionKind.englishListen},
          gradeWeights: allGrades(),
          sameGroupDistractors: true,
        )) {
          final theme = q.poem.dynasty;
          final others = kEnglishWords.where((w) => w.dynasty == theme).map((w) => w.title);
          for (final o in q.options) {
            if (o == q.poem.title) continue;
            total++;
            if (others.contains(o)) sameTheme++;
          }
        }
      }
      expect(total, greaterThan(0));
      expect(sameTheme / total, greaterThan(0.5),
          reason: '同主题干扰项占比过低：$sameTheme/$total');
    });

    test('认词义：题干是英文词，答案是该词的中文释义', () {
      final engine = englishEngine(23);
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 8,
          kinds: <QuestionKind>{QuestionKind.englishMeaning},
          gradeWeights: allGrades(),
        )) {
          expect(q.focus, q.poem.title);
          expect(q.answerText, q.poem.author);
          expect(q.options.toSet().length, q.options.length,
              reason: '中文释义重复会出两个正确答案：${q.options}');
          // 干扰项不能是单个英文字母（那是字母条目的释义字段），
          // 否则会出「b」这种选项。中文释义只有一个字（如「鱼」）是正常的。
          for (final o in q.options) {
            expect(
              RegExp(r'^[a-zA-Z]$').hasMatch(o),
              isFalse,
              reason: '干扰项混进了字母条目：$o',
            );
          }
        }
      }
    });

    test('大小写配对：题干是大写字母，答案是小写字母', () {
      final engine = englishEngine(29);
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 8,
          kinds: <QuestionKind>{QuestionKind.englishCase},
          gradeWeights: allGrades(),
        )) {
          expect(q.focus.length, 1);
          expect(q.focus, q.focus.toUpperCase(), reason: '题干应是大写字母');
          expect(q.answerText.length, 1);
          expect(q.answerText, q.poem.author);
          expect(q.options.toSet().length, q.options.length);
        }
      }
    });

    test('拼单词：挖掉一个字母，答案唯一且字池含答案', () {
      final engine = englishEngine(31);
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 8,
          kinds: <QuestionKind>{QuestionKind.englishSpell},
          gradeWeights: allGrades(),
        )) {
          expect(q.answerChars.length, 1, reason: '拼写题每次只挖一个字母');
          final answer = q.answerChars.single;
          expect(q.charPool.contains(answer), isTrue, reason: '字池里没有正确答案');
          expect(q.charPool.toSet().length, q.charPool.length,
              reason: '字池有重复字母：${q.charPool}');
          // 挖空后拼回去要能还原原词。
          expect('${q.blankBefore}$answer${q.blankAfter}', q.poem.title,
              reason: '挖空与答案对不上：${q.blankBefore}_${q.blankAfter}');
          // 首字母不挖：那是孩子最先记住的。
          expect(q.blankBefore, isNotEmpty, reason: '不应挖首字母');
        }
      }
    });

    test('听句选义：题干留空，选项是中文句子', () {
      final engine = englishEngine(37);
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 6,
          kinds: <QuestionKind>{QuestionKind.englishSentence},
          gradeWeights: allGrades(),
        )) {
          expect(q.focus, isEmpty);
          expect(q.options.toSet().length, q.options.length);
          expect(q.poem.title, contains(' '), reason: '句子题应围绕整句出题');
        }
      }
    });

    test('一局内每条只出一次', () {
      final engine = englishEngine(41);
      for (var round = 0; round < 15; round++) {
        final qs = engine.generate(
          count: 10,
          kinds: kEnglishTopic.kinds,
          gradeWeights: allGrades(),
        );
        final ids = qs.map((q) => q.poem.id).toList();
        expect(ids.toSet().length, ids.length, reason: '同一条目出了多题');
      }
    });

    test('听音打字：单词与句子都能出，题干留空、有提示与标准答案', () {
      final engine = englishEngine(53);
      var wordCount = 0;
      var sentenceCount = 0;
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 10,
          kinds: <QuestionKind>{QuestionKind.englishDictation},
          gradeWeights: allGrades(),
        )) {
          expect(q.isTyping, isTrue);
          expect(q.focus, isEmpty, reason: '听音题不能把答案写在题干里');
          expect(q.typedAnswer, q.poem.title);
          expect(q.answerText, q.typedAnswer);
          expect(q.hint, isNotEmpty, reason: '打字题应给首字母提示');
          if (q.poem.title.contains(' ')) {
            sentenceCount++;
          } else {
            wordCount++;
          }
        }
      }
      expect(wordCount, greaterThan(0));
      expect(sentenceCount, greaterThan(0));
    });

    test('数字互转：两个方向都能出，选项唯一、带提示且答案与题干对应', () {
      final engine = englishEngine(59);
      var d2e = 0;
      var e2d = 0;
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 10,
          kinds: <QuestionKind>{QuestionKind.englishNumber},
          gradeWeights: allGrades(),
        )) {
          expect(q.kind, QuestionKind.englishNumber);
          expect(q.options.toSet().length, q.options.length,
              reason: '数字题选项重复：${q.options}');
          expect(q.prompt, contains('（'), reason: '数字题应带位数或词数提示');
          if (q.focus == q.poem.author) {
            d2e++;
            expect(q.answerText, q.poem.title);
            for (final o in q.options) {
              expect(o, isNot(RegExp(r'^\d+$')), reason: '数字→英文的选项应是英文');
            }
          } else {
            e2d++;
            expect(q.focus, q.poem.title);
            expect(q.answerText, q.poem.author);
          }
        }
      }
      expect(d2e, greaterThan(0));
      expect(e2d, greaterThan(0));
    });

    test('时间短语能走听音打字，普通数字不进听写', () {
      final engine = englishEngine(79);
      final produced = <String>[];
      for (var round = 0; round < 10; round++) {
        for (final q in engine.generate(
          count: 15,
          kinds: <QuestionKind>{QuestionKind.englishDictation},
          gradeWeights: <int, double>{for (final e in kEnglish) e.grade: 1.0},
        )) {
          produced.add(q.poem.id);
        }
      }
      final timeIds = kEnglishNumbers
          .where((e) => e.dynasty == '时刻')
          .map((e) => e.id)
          .toSet();
      expect(produced.any(timeIds.contains), isTrue,
          reason: '时间短语应能出听音打字');
      final plainNumberIds = kEnglishNumbers
          .where((e) => e.dynasty == '数字')
          .map((e) => e.id)
          .toSet();
      expect(produced.any(plainNumberIds.contains), isFalse,
          reason: '普通数字走英文互转，不应进听写');
    });

    test('数字与短语不会混进单词类题型', () {
      final engine = englishEngine(83);
      final numberIds = kEnglishNumbers.map((e) => e.id).toSet();
      final phraseIds = kEnglishSentences.map((e) => e.id).toSet();
      for (final kind in <QuestionKind>[
        QuestionKind.englishListen,
        QuestionKind.englishMeaning,
        QuestionKind.englishSpell,
      ]) {
        for (var round = 0; round < 10; round++) {
          for (final q in engine.generate(
            count: 10,
            kinds: <QuestionKind>{kind},
            gradeWeights: allGrades(),
          )) {
            expect(numberIds.contains(q.poem.id), isFalse,
                reason: '$kind 出了数字条目：${q.poem.title}');
            expect(phraseIds.contains(q.poem.id), isFalse,
                reason: '$kind 出了句子/短语条目：${q.poem.title}');
          }
        }
      }
    });

    test('拼读科目只出拼读题型，两型都能出满一局', () {
      expect(kPhonicsTopic.kinds, <QuestionKind>{
        QuestionKind.phonicsSound,
        QuestionKind.phonicsBlend,
      });
      for (final k in kPhonicsTopic.kinds) {
        expect(isEnglishKind(k), isTrue);
      }
      for (final kind in kPhonicsTopic.kinds) {
        final engine = QuizEngine(poems: kPhonics, random: Random(61));
        var produced = 0;
        for (var round = 0; round < 8; round++) {
          produced += engine.generate(
            count: 6,
            kinds: <QuestionKind>{kind},
            gradeWeights: const <int, double>{1: 1.0, 2: 1.0, 3: 1.0},
          ).length;
        }
        expect(produced, greaterThan(0), reason: '$kind 一道题都出不来');
      }
    });

    test('拼读听音：题干留空，干扰项不在例词里出现，答案唯一', () {
      final engine = QuizEngine(poems: kPhonics, random: Random(67));
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 8,
          kinds: <QuestionKind>{QuestionKind.phonicsSound},
          gradeWeights: const <int, double>{1: 1.0, 2: 1.0, 3: 1.0},
        )) {
          expect(q.focus, isEmpty);
          expect(q.options.toSet().length, q.options.length);
          expect(q.answerText, q.poem.title);
          final word = q.poem.lines.first.toLowerCase();
          for (final o in q.options) {
            if (o == q.answerText) continue;
            expect(word.contains(o.toLowerCase()), isFalse,
                reason: '干扰项 $o 也出现在例词 $word 里，会变成第二个正确答案');
            // 同音素的字母组合也是正确答案（c/k/ck 都发 /k/），不能当干扰项。
            final samePhoneme = kPhonics.any(
              (p) => p.title == o && p.author == q.poem.author,
            );
            expect(samePhoneme, isFalse,
                reason: '干扰项 $o 与 ${q.poem.title} 同音素，选项里有两个正确答案');
          }
        }
      }
    });

    test('拼读合成：题干是切块的字母组合，答案是例词', () {
      final engine = QuizEngine(poems: kPhonics, random: Random(71));
      for (var round = 0; round < 20; round++) {
        for (final q in engine.generate(
          count: 8,
          kinds: <QuestionKind>{QuestionKind.phonicsBlend},
          gradeWeights: const <int, double>{1: 1.0, 2: 1.0, 3: 1.0},
        )) {
          expect(q.focus, contains(' · '));
          expect(q.focus.replaceAll(' · ', ''), q.answerText,
              reason: '切块拼回去应等于答案词');
          expect(q.answerText, q.poem.lines.first);
          expect(q.options.toSet().length, q.options.length);
        }
      }
    });

    test('已掌握条目排到最后：还有未掌握可出时不出已掌握', () {
      final engine = englishEngine(73);
      final mastered = kEnglish
          .firstWhere((p) => p.title == 'cat')
          .id;
      final allIds = kEnglish.map((p) => p.id).toSet();
      for (var round = 0; round < 10; round++) {
        final qs = engine.generate(
          count: 10,
          kinds: kEnglishTopic.kinds,
          gradeWeights: allGrades(),
          practicedIds: allIds,
          masteredIds: <String>{mastered},
        );
        expect(qs.any((q) => q.poem.id == mastered), isFalse,
            reason: '未掌握条目还很多，不应轮到已掌握的 cat');
      }
    });

    test('题库不足时按实际题数返回，不崩', () {
      final engine = englishEngine(43);
      final qs = engine.generate(
        count: 999,
        kinds: kEnglishTopic.kinds,
        gradeWeights: allGrades(),
      );
      expect(qs.length, lessThanOrEqualTo(kEnglish.length));
      expect(qs, isNotEmpty);
    });
  });

  group('音频键', () {
    test('单词与字母的键名与生成脚本一致', () {
      expect(EnglishAudioKeys.word('cat'), 'word_cat');
      expect(EnglishAudioKeys.letter('A'), 'letter_a');
      expect(EnglishAudioKeys.letterWord('apple'), 'letterword_apple');
      expect(EnglishAudioKeys.wordSentence('cat'), 'sent_cat');
    });

    test('句子键按下标补零', () {
      expect(EnglishAudioKeys.sentence(0), 'sentence_00');
      expect(EnglishAudioKeys.sentence(13), 'sentence_13');
    });

    test('拼读例词键名与生成脚本一致', () {
      expect(EnglishAudioKeys.phonicsWord('ship'), 'phonics_ship');
    });

    test('学习页按分组选对键：字母读字母名，句子读整句', () {
      expect(EntrySpeakButton.audioKeyForEntry('C', '辅音字母'), 'letter_c');
      expect(EntrySpeakButton.audioKeyForEntry('cat', '动物'), 'word_cat');
      expect(EntrySpeakButton.audioKeyForEntry('Thank you.', '问候'), 'sentence_13');
    });

    test('中文条目没有音频键', () {
      expect(EntrySpeakButton.audioKeyForEntry('静夜思', '唐'), isNull);
    });

    test('拼读条目按阶段找例词音频，数字条目按数字形式找音频', () {
      expect(
        EntrySpeakButton.audioKeyForEntry('sh', '第2阶'),
        EnglishAudioKeys.phonicsWord('ship'),
      );
      expect(EntrySpeakButton.audioKeyForEntry('Twenty', '数字'), 'number_20');
      expect(
        EntrySpeakButton.audioKeyForEntry('Quarter to three', '时刻'),
        'number_2_45',
      );
    });

    test('题库里每个词都能反查到音频键', () {
      for (final e in kEnglishWords) {
        expect(EntrySpeakButton.audioKeyForEntry(e.title, e.dynasty), isNotNull,
            reason: '${e.title} 没有对应音频键');
      }
      for (final e in kEnglishLetters) {
        expect(EntrySpeakButton.audioKeyForEntry(e.title, e.dynasty), isNotNull);
      }
    });
  });

  group('打字题容错判定', () {
    test('大小写与标点归一', () {
      expect(matchesEnglishAnswer(input: '  Cat ', target: 'cat'), isTrue);
      expect(matchesEnglishAnswer(input: 'hello', target: 'Hello!'), isTrue);
    });

    test('冠词容忍', () {
      expect(
        matchesEnglishAnswer(input: 'cat is black', target: 'The cat is black.'),
        isTrue,
      );
      expect(
        matchesEnglishAnswer(input: 'I have an apple', target: 'I have apple.'),
        isTrue,
      );
    });

    test('同义词与缩写归一', () {
      expect(matchesEnglishAnswer(input: 'thanks', target: 'Thank you.'), isTrue);
      expect(matchesEnglishAnswer(input: 'hi', target: 'Hello!'), isTrue);
      expect(
        matchesEnglishAnswer(input: "I'm hungry", target: 'I am hungry.'),
        isTrue,
      );
    });

    test('数字等价', () {
      expect(matchesEnglishAnswer(input: '20', target: 'Twenty'), isTrue);
      expect(matchesEnglishAnswer(input: '100', target: 'One hundred'), isTrue);
      expect(matchesEnglishAnswer(input: 'two', target: '2'), isTrue);
    });

    test('短词不容忍错拼，长子允许 1~2 个编辑', () {
      expect(matchesEnglishAnswer(input: 'cot', target: 'cat'), isFalse);
      expect(matchesEnglishAnswer(input: 'aple', target: 'apple'), isTrue);
      expect(
        matchesEnglishAnswer(input: 'buterfly', target: 'butterfly'),
        isTrue,
      );
      expect(
        matchesEnglishAnswer(input: 'completelywrong', target: 'butterfly'),
        isFalse,
      );
    });

    test('子串包含要求长短比 ≥ 0.6，且只用于句子/短语', () {
      expect(matchesEnglishAnswer(input: 'good', target: 'Good morning!'), isFalse);
      expect(
        matchesEnglishAnswer(input: 'how are', target: 'How are you?'),
        isTrue,
      );
      // 单词不走子串：'at' 不能判对 'cat'。
      expect(matchesEnglishAnswer(input: 'at', target: 'cat'), isFalse);
      expect(matchesEnglishAnswer(input: 'an', target: 'ant'), isFalse);
      expect(matchesEnglishAnswer(input: 'cats', target: 'cat'), isFalse);
    });

    test('数字不同的句子不算近拼写', () {
      expect(
        matchesEnglishAnswer(input: 'I have 2 cats', target: 'I have 20 cats.'),
        isFalse,
      );
      expect(
        matchesEnglishAnswer(input: 'I have 2 cats', target: 'I have two cats.'),
        isTrue,
      );
    });

    test('空输入不算对，斜杠分隔多答案与括号变体都接受', () {
      expect(matchesEnglishAnswer(input: '   ', target: 'cat'), isFalse);
      expect(matchesEnglishAnswer(input: 'mom', target: 'mom/mother'), isTrue);
      expect(matchesEnglishAnswer(input: 'mother', target: 'mom/mother'), isTrue);
      expect(
        matchesEnglishAnswer(input: 'hello', target: 'Hello (informal)'),
        isTrue,
      );
      expect(
        matchesEnglishAnswer(input: 'mum', target: 'mom (mum)'),
        isTrue,
      );
    });
  });

  group('展示文案', () {
    test('不带书名号，摘要为「词 · 释义」', () {
      final word = kEnglishWords.firstWhere((e) => e.title == 'cat');
      expect(kEnglishTopic.displayNameOf(word), 'cat');
      expect(kEnglishTopic.displaySummaryOf(word), 'cat · 猫');
      expect(kEnglishTopic.displayNameOf(word), isNot(contains('《')));
    });

    test('展开正文按行分开，不挤成一行', () {
      final word = kEnglishWords.firstWhere((e) => e.title == 'cat');
      final detail = kEnglishTopic.displayDetailOf(word);
      expect(detail, contains('\n'), reason: '英文例句与中文翻译应分行');
      expect(detail, contains('A cat can run.'));
    });
  });
}
