import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:poem_quiz/data/english_audio.dart';
import 'package:poem_quiz/data/phonics.dart';
import 'package:poem_quiz/data/quiz_engine.dart';
import 'package:poem_quiz/data/topics.dart';
import 'package:poem_quiz/models/question.dart';
import 'package:poem_quiz/widgets/speech.dart';

void main() {
  group('拼读科目', () {
    test('挂在英语组下，二级短名「拼读」，题型恰好两型', () {
      expect(kPhonicsTopic.id, 'phonics');
      expect(kPhonicsTopic.group, 'english');
      expect(kPhonicsTopic.tabLabel, '拼读');
      expect(kPhonicsTopic.kinds, <QuestionKind>{
        QuestionKind.phonicsSound,
        QuestionKind.phonicsBlend,
      });
      expect(kTopics.contains(kPhonicsTopic), isTrue);
    });

    test('题库完整性：id 唯一、阶段齐全、音素与例词释义非空', () {
      final ids = kPhonics.map((e) => e.id).toSet();
      expect(ids.length, kPhonics.length);
      final phases = kPhonics.map((e) => e.dynasty).toSet();
      for (final p in <String>['第1阶', '第2阶', '第3阶', '第4阶']) {
        expect(phases.contains(p), isTrue, reason: '缺少 $p');
      }
      for (final e in kPhonics) {
        expect(e.author.startsWith('/'), isTrue, reason: '${e.title} 音素格式不对');
        expect(e.lines.length, 2, reason: '${e.title} 应有例词与中文');
        expect(e.lines.first, isNotEmpty);
        expect(e.lines.last, isNotEmpty);
      }
    });

    test('学习页喇叭：同形条目按例词区分，区分不了不播', () {
      expect(
        EntrySpeakButton.audioKeyForEntry('oo', '第2阶', detail: 'food\n食物'),
        EnglishAudioKeys.phonicsWord('food'),
      );
      expect(
        EntrySpeakButton.audioKeyForEntry('oo', '第2阶', detail: 'book\n书'),
        EnglishAudioKeys.phonicsWord('book'),
      );
      expect(
        EntrySpeakButton.audioKeyForEntry('oo', '第2阶'),
        isNull,
        reason: '两个 oo 无法区分时应不播，避免播错音频',
      );
      expect(
        EntrySpeakButton.audioKeyForEntry('sh', '第2阶'),
        EnglishAudioKeys.phonicsWord('ship'),
      );
    });

    test('听音辨音：干扰项不与答案同音素，也不出现在例词里', () {
      final engine = QuizEngine(poems: kPhonics, random: Random(101));
      final weights = <int, double>{1: 1.0, 2: 1.0, 3: 1.0};
      for (var round = 0; round < 30; round++) {
        final qs = engine.generate(
          count: 8,
          kinds: <QuestionKind>{QuestionKind.phonicsSound},
          gradeWeights: weights,
        );
        for (final q in qs) {
          expect(q.options.toSet().length, q.options.length, reason: '选项重复');
          expect(q.answerText, q.poem.title);
          final word = q.poem.lines.first.toLowerCase();
          for (final o in q.options) {
            if (o == q.answerText) continue;
            expect(
              kPhonics.any((p) => p.title == o && p.author == q.poem.author),
              isFalse,
              reason: '干扰项 $o 与 ${q.poem.title} 同音素，会出现两个正确答案',
            );
            expect(word.contains(o.toLowerCase()), isFalse,
                reason: '干扰项 $o 出现在例词 $word 里');
          }
        }
      }
    });

    test('拼读合成：例词与字母组合相同的条目不参与，不泄答案', () {
      final engine = QuizEngine(poems: kPhonics, random: Random(103));
      final weights = <int, double>{1: 1.0, 2: 1.0, 3: 1.0};
      for (var round = 0; round < 30; round++) {
        for (final q in engine.generate(
          count: 8,
          kinds: <QuestionKind>{QuestionKind.phonicsBlend},
          gradeWeights: weights,
        )) {
          expect(q.poem.title, isNot('ear'));
          expect(q.focus.replaceAll(' · ', ''), q.answerText);
          expect(q.focus, isNot(q.answerText), reason: '题干不能直接等于答案');
        }
      }
    });
  });
}
