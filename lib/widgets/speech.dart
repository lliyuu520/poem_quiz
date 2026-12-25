import 'package:flutter/material.dart';

import '../data/english.dart';
import '../data/english_audio.dart';
import '../data/phonics.dart';
import '../data/speech_audio.dart';
import '../data/topic.dart';
import '../models/poem.dart';
import '../models/question.dart';
import '../theme/app_theme.dart';

/// 答题页里的英语语音。
///
/// 单独成文件是因为它引入 `audioplayers` 与网络下载，而其它科目完全用不到；
/// 放在 `quiz_page.dart` 里会让诗词科目的构建路径也拖上这套依赖。

/// 慢速播放倍率：听音题干与学习/错题本词条的「慢速」按钮共用。
const double kSlowPlaybackRate = 0.7;

/// 喇叭按钮：点一下播放，播放中显示波纹。
///
/// [audioKey] 为空或音频取不到时按钮置灰，但**不挡住答题**——题目本身仍可作答。
/// 英语以听为主，所以按钮做得比常规图标大（56dp），孩子容易点中。
class SpeakButton extends StatefulWidget {
  const SpeakButton({
    super.key,
    required this.audioKey,
    this.size = 56,
    this.color,
    this.label,
    this.rate = 1.0,
  });

  /// 英语或拼音的音频键，为 null 时按钮不可用。
  final String? audioKey;
  final double size;
  final Color? color;

  /// 按钮旁的文字说明，如「再听一遍」。
  final String? label;

  /// 播放速度：1.0 常速；0.7 慢速（`EnglishPrompt` 与词条列表的慢速按钮）。
  final double rate;

  @override
  State<SpeakButton> createState() => _SpeakButtonState();
}

class _SpeakButtonState extends State<SpeakButton> {
  bool _loading = false;
  bool _failed = false;
  bool _pressed = false;

  Future<void> _play() async {
    final key = widget.audioKey;
    if (key == null || _loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final ok = await SpeechAudio.instance.play(key, rate: widget.rate);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? AppColors.seal;
    final enabled = widget.audioKey != null && !_loading;
    final semanticLabel = widget.audioKey == null || _failed
        ? '暂无音频'
        : _loading
        ? '正在加载音频'
        : widget.rate < 1.0
        ? '慢速朗读'
        : (widget.label ?? '朗读');

    // 转圈尺寸要 clamp：`size * 0.36` 在 size=40 时只有 14px，
    // 再被 Center 挤压后几乎看不见，看起来像「点了没反应」。
    final spinnerSize = (widget.size * 0.42).clamp(18.0, 30.0);

    final button = Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        // 用 GestureDetector 而不是只靠 InkWell：这个按钮会被放进
        // 不同父级（答题卡片、填空题干、列表项），其中有的不在 Material 上下文里，
        // InkWell 会静默失效（点击无响应、也没有水波纹）。
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? _play : null,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          child: Material(
            color: _failed
                ? AppColors.line
                : c.withValues(alpha: _pressed ? 0.24 : 0.12),
            shape: const CircleBorder(),
            child: Center(
              child: _loading
                  ? SizedBox(
                      width: spinnerSize,
                      height: spinnerSize,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.6,
                        valueColor: AlwaysStoppedAnimation<Color>(c),
                      ),
                    )
                  : Icon(
                      _failed ? Icons.volume_off : Icons.volume_up_rounded,
                      size: widget.size * 0.5,
                      color: _failed ? AppColors.inkFaint : c,
                    ),
            ),
          ),
        ),
      ),
    );

    if (widget.label == null) return button;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        button,
        const SizedBox(height: 6),
        Text(
          _failed ? '暂无音频' : widget.label!,
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.inkFaint,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}

/// 题干区：英语题的题干可能是「只有音频」，也可能是「词 + 喇叭」。
///
/// 听音类题判题后题干只留喇叭（可以再听一遍对照）；原文与释义由答题页
/// 底部的反馈卡给出，正确选项也会高亮，题干里不再重复一份——判题后
/// 题干、选项、反馈叠起来本来就长，能省一段是一段。
///
/// **题干不画插画**：认词义题的选项就是中文释义，旁边画一只猫等于直接把
/// 「cat = 猫」告诉孩子，考不出词汇。插画改在判题后的反馈卡里出现
/// （见 `quiz_page.dart` 的 `_Feedback`），那时是复习而不是答题。
class EnglishPrompt extends StatelessWidget {
  const EnglishPrompt({
    super.key,
    required this.question,
    required this.topic,
    required this.verdict,
    this.enlarged = false,
  });

  final Question question;
  final Topic topic;
  final bool? verdict;

  /// 宽屏舞台模式：喇叭、插画与词字号整体放大。
  final bool enlarged;

  @override
  Widget build(BuildContext context) {
    final key = _audioKeyFor(question);
    // 听音类题的题干留空，屏幕只给喇叭。
    final audioOnly = question.focus.isEmpty;

    return Column(
      children: <Widget>[
        if (audioOnly) ...<Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SpeakButton(
                audioKey: key,
                size: enlarged ? 96 : 72,
                label: verdict == null ? '点这里听' : '再听一遍',
              ),
              const SizedBox(width: 12),
              SpeakButton(
                audioKey: key,
                size: enlarged ? 64 : 52,
                rate: kSlowPlaybackRate,
                label: '慢速',
              ),
            ],
          ),
        ] else ...<Widget>[
          // 词 / 字母：只给词与喇叭，不给插画（认词义题画图等于给答案）。
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text(
                  question.focus,
                  textAlign: TextAlign.center,
                  style: serif(
                    enlarged ? 38 : 30,
                    height: 1.4,
                    spacing: 2,
                    content: true,
                  ),
                ),
              ),
              if (key != null) ...<Widget>[
                const SizedBox(width: 12),
                SpeakButton(audioKey: key, size: enlarged ? 52 : 48),
              ],
            ],
          ),
        ],
      ],
    );
  }

  /// 题目 → 音频键。听音题播单词，听句题播句子，认词义题播该词。
  static String? _audioKeyFor(Question q) {
    final entry = q.poem;
    switch (q.kind) {
      case QuestionKind.englishListen:
      case QuestionKind.englishMeaning:
      case QuestionKind.englishSpell:
        return EnglishAudioKeys.word(entry.title);
      case QuestionKind.englishCase:
        return EnglishAudioKeys.letter(entry.title);
      case QuestionKind.englishSentence:
        // 句子条目的 id 里没有下标，用文本反查。
        return _sentenceKeyOf(entry.title);
      case QuestionKind.englishDictation:
        // 听音打字：时间短语与数字播数字音频，句子/短语播句子音频，其余播单词。
        if (_isNumberEntry(entry)) {
          return EnglishAudioKeys.number(entry.author);
        }
        final sentenceKey = _sentenceKeyOf(entry.title);
        if (sentenceKey != null) return sentenceKey;
        return EnglishAudioKeys.word(entry.title);
      case QuestionKind.englishNumber:
        // 只有「英文题干 → 选数字」方向挂喇叭（播的是题干本身）；
        // 「数字题干 → 选英文」方向播英文就等于把答案念出来，不能挂。
        return q.focus == entry.title
            ? EnglishAudioKeys.number(entry.author)
            : null;
      case QuestionKind.phonicsSound:
        // 听音辨字母组合：播例词音频。
        return entry.lines.isEmpty
            ? null
            : EnglishAudioKeys.phonicsWord(entry.lines.first);
      default:
        return null;
    }
  }

  static bool _isNumberEntry(Poem entry) =>
      (entry.dynasty == '数字' || entry.dynasty == '时刻') &&
      RegExp(r'^[0-9:]+$').hasMatch(entry.author);

  /// 句子文本 → 音频键。句子条目在题库里的顺序决定下标，见 `kEnglishSentences`。
  static String? _sentenceKeyOf(String text) {
    final i = kEnglishSentenceTexts.indexOf(text);
    if (i < 0) return null;
    return EnglishAudioKeys.sentence(i);
  }
}

/// 学习页 / 错题本里给英语条目加的喇叭。
///
/// 与答题页分开是因为列表里的按钮更小，且要按条目类型选音频键
/// （字母读字母名，词读词，句子读整句）。
class EntrySpeakButton extends StatelessWidget {
  const EntrySpeakButton({
    super.key,
    required this.title,
    required this.group,
    this.detail,
  });

  /// 条目名（大写字母 / 英文词 / 整句）。
  final String title;

  /// 条目分组，用来区分字母、拼读、数字与其它。
  final String group;

  /// 展开正文（用于拼读同形条目如 `oo` 区分例词，可空）。
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final key = audioKeyForEntry(title, group, detail: detail);
    if (key == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SpeakButton(audioKey: key, size: 48),
        const SizedBox(width: 4),
        SpeakButton(
          audioKey: key,
          size: 48,
          rate: kSlowPlaybackRate,
          label: '慢速',
        ),
      ],
    );
  }

  /// 条目 → 音频键。找不到对应音频时返回 null（按钮不显示）。
  static String? audioKeyForEntry(String title, String group, {String? detail}) {
    if (group == '元音字母' || group == '辅音字母') {
      return EnglishAudioKeys.letter(title);
    }
    // 拼读条目：按「阶段 + 字母组合」找到例词音频。
    if (RegExp(r'^第[1-4]阶$').hasMatch(group)) {
      final matches = kPhonics
          .where((p) => p.dynasty == group && p.title == title && p.lines.isNotEmpty)
          .toList();
      if (matches.isEmpty) return null;
      // 同形条目（如 oo /ʊ/ 与 oo /uː/）按例词在正文里出现来区分；
      // 区分不了就不播，避免播错另一个词的音频。
      final p = matches.length == 1
          ? matches.first
          : matches.where((m) => detail != null && detail.contains(m.lines.first)).firstOrNull;
      return p == null ? null : EnglishAudioKeys.phonicsWord(p.lines.first);
    }
    // 数字与时刻条目：按数字形式取音频键。
    if (group == '数字' || group == '时刻') {
      for (final p in kEnglishNumbers) {
        if (p.dynasty == group && p.title == title) {
          return EnglishAudioKeys.number(p.author);
        }
      }
      return null;
    }
    final idx = kEnglishSentenceTexts.indexOf(title);
    if (idx >= 0) return EnglishAudioKeys.sentence(idx);
    // 剩下的是单词。只接受纯字母，避免把中文条目或数字条目误当单词。
    if (RegExp(r'^[a-z]+$').hasMatch(title)) {
      return EnglishAudioKeys.word(title);
    }
    return null;
  }
}
