import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/account_service.dart';
import '../data/grade.dart';
import '../data/practice_scope.dart';
import '../data/profile.dart';
import '../data/progress_store.dart';
import '../data/quiz_engine.dart';
import '../data/quiz_session.dart';
import '../data/sudoku.dart';
import '../data/topic.dart';
import '../data/topics.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import 'quiz_page.dart';
import 'settings_page.dart';
import 'study_page.dart';
import 'sudoku_page.dart';
import 'wrong_book_page.dart';

/// 首页：按出生年月定学龄、选玩法，开始一局。
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.store,
    required this.topic,
    required this.profile,
    this.account,
    this.stores,
    this.topics,
    required this.onSwitchTopic,
  });

  final ProgressStore store;
  final Topic topic;

  /// 全局个人档案（出生年月）。学龄由它推算，改动后根壳整树重建。
  final UserProfile profile;

  /// 账号会话；与全部存档一起透传给设置页的云同步入口。
  final AccountService? account;
  final Map<String, ProgressStore>? stores;
  final List<Topic>? topics;

  /// 切换科目。由根壳重建存档与页面树。
  final void Function(Topic topic) onSwitchTopic;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late QuizEngine _engine = QuizEngine(poems: widget.topic.entries);

  /// 当前选中的玩法。玩法默认「快问快答」；学龄不再手选，由出生年月推算。
  GameMode _mode = GameMode.quick;

  /// 数独当前选中的难度档。开局时沿用上次通关的最高档。
  SudokuDifficulty _difficulty = SudokuDifficulty.one;

  /// 本科目的练习范围与难度策略。按科目记忆（存在该科目的存档里）。
  late PracticeScope _scope = widget.store.practiceScope;
  late ChallengeTier _tier = widget.store.challengeTier;

  /// 每个学科组记住上次选中的子科目，避免从数学切回语文总落在诗词。
  /// 只存内存，重启回默认——落盘要给存档加字段，不值当。
  final Map<String, String> _lastSubTopic = <String, String>{};

  /// 最近停留的学科科目 id（非数独）。数独首页的「去学习」入口用它回去；
  /// 启动直接落在数独时没有记录，回落默认科目。只存内存，同 [_lastSubTopic]。
  String? _lastSubjectId;

  @override
  void initState() {
    super.initState();
    _difficulty = _highestUnlocked;
    if (!widget.topic.isBoardGame) _lastSubjectId = widget.topic.id;
    _lastSubTopic[widget.topic.group] = widget.topic.id;
  }

  /// 切换科目时根壳复用本 Widget（不再强制整树重建），这里同步本科目的
  /// 局部状态：题库引擎、难度档、练习范围与难度策略都按科目各自记忆。
  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.topic.id == widget.topic.id) return;
    _engine = QuizEngine(poems: widget.topic.entries);
    _difficulty = _highestUnlocked;
    _scope = widget.store.practiceScope;
    _tier = widget.store.challengeTier;
    _mode = GameMode.quick;
    // 离开学科（如进数独）时记住它，「去学习」好回去。
    if (!oldWidget.topic.isBoardGame) _lastSubjectId = oldWidget.topic.id;
    if (!widget.topic.isBoardGame) _lastSubTopic[widget.topic.group] = widget.topic.id;
  }

  /// 选中一个具体科目：记住它所属组的子科目，再交给根壳切存档。
  /// 数独是游戏入口，不进学科组的记忆表。
  void _onSelectTopic(Topic topic) {
    if (!topic.isBoardGame) _lastSubTopic[topic.group] = topic.id;
    widget.onSwitchTopic(topic);
  }

  /// 数独独立入口：从当前学科切到数独棋盘页。经注入的 topics 找棋盘科目，
  /// 找不到时静默返回，避免构造方传了不含数独的列表时抛 StateError。
  void _onPlaySudoku() {
    final board = (widget.topics ?? kTopics).where((t) => t.isBoardGame);
    if (board.isEmpty) return;
    widget.onSwitchTopic(board.first);
  }

  /// 数独首页的「去学习」入口：回到最近停留的学科科目。它是数独首页唯一的
  /// 切科出口（数独不挂学科组，一级 tab 在这里不渲染）——没有它，进了数独
  /// 就只能杀进程退出。记录缺失或科目已不在题库时回落默认科目。
  void _onExitSudoku() {
    final topics = widget.topics ?? kTopics;
    final target = _lastSubjectId == null
        ? null
        : topics.where((t) => t.id == _lastSubjectId).firstOrNull;
    _onSelectTopic(target ?? kDefaultTopic);
  }

  /// 点一级学科组：切到该组上次选中的子科目（默认第一个）。
  ///
  /// 记住的子科目现在可能高于推算学龄（新增子科目后，或改了出生年月），
  /// 落回该组第一个适龄科目；整组都超纲就停在第一个并显示提示卡，
  /// 不静默跳走——用户点了语文就该看到语文。
  ///
  /// 判据用该科目**自己的存档范围**（显式选过年级的科目不算超纲），
  /// 与首页 `_plan`、启动路径同一套。
  void _onSelectGroup(String groupId) {
    if (widget.topic.group == groupId) return;
    final candidates = (widget.topics ?? kTopics)
        .where((t) => t.group == groupId)
        .toList();
    if (candidates.isEmpty) return;
    final remembered = _lastSubTopic[groupId];
    final target = candidates.firstWhere(
      (t) => t.id == remembered,
      orElse: () => candidates.first,
    );
    if (_isBlocked(target)) {
      final usable = candidates.where((t) => !_isBlocked(t));
      if (usable.isNotEmpty) {
        _onSelectTopic(usable.first);
        return;
      }
    }
    _onSelectTopic(target);
  }

  /// 某科目按它自己的存档范围是否整体超纲。
  ///
  /// 用该科目的 `ProgressStore`——不能拿当前科目的 `_plan`，也不能只看推荐，
  /// 否则「家长给自己显式选了七年级」的科目会被误判成超纲。
  bool _isBlocked(Topic topic) {
    final store = widget.stores?[topic.id] ?? _store;
    return resolvePracticePlan(
      scope: store.practiceScope,
      entries: topic.entries,
      recommendation: _recommendation,
    ).aboveLevel;
  }

  /// 已解锁的最高档。开局默认落在这里，孩子不用每次往上翻。
  SudokuDifficulty get _highestUnlocked {
    var best = SudokuDifficulty.one;
    for (final level in SudokuDifficulty.values) {
      final prev = level.previous;
      if (prev == null ||
          widget.store.clearedOf(prev.name) >= level.unlockAfter) {
        best = level;
      } else {
        break;
      }
    }
    return best;
  }

  ProgressStore get _store => widget.store;

  /// 由出生年月推算的推荐学龄。只作为「跟随推荐」的默认值与提示，不锁定范围。
  GradeRecommendation get _recommendation =>
      recommendForBirth(widget.profile.birthYear, widget.profile.birthMonth);

  /// 本局出题计划：范围 + 难度策略解析后的年级权重、选项数与题型配比。
  PracticePlan get _plan => resolvePracticePlan(
    scope: _scope,
    entries: widget.topic.entries,
    recommendation: _recommendation,
    tier: _tier,
  );

  /// 打开范围/难度选择面板。选完写回该科目的存档。
  Future<void> _pickScope() async {
    final result =
        await showModalBottomSheet<({PracticeScope scope, ChallengeTier tier})>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _ScopeSheet(
            scope: _scope,
            tier: _tier,
            topic: widget.topic,
            recommendation: _recommendation,
          ),
        );
    if (result == null) return;
    await _store.setPracticeScope(result.scope);
    await _store.setChallengeTier(result.tier);
    if (!mounted) return;
    setState(() {
      _scope = result.scope;
      _tier = result.tier;
    });
  }

  Future<void> _start() async {
    // 数独没有题库也不走答题页，直接开盘。
    if (widget.topic.isBoardGame) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SudokuPage(store: _store, difficulty: _difficulty),
        ),
      );
      if (mounted) setState(() {}); // 通关后解锁状态与进度条要刷新
      return;
    }

    final plan = _plan;
    // 超纲科目不开局（按钮已置灰，这里兜住其他调用路径，如快捷键/测试）。
    if (plan.aboveLevel) {
      _toast('「${widget.topic.name}」高于当前学龄，暂无适龄条目');
      return;
    }
    final session = buildSession(
      engine: _engine,
      topic: widget.topic,
      count: _mode.count,
      plan: plan,
      preferPoemIds: _mode.useWrongBook
          ? _store.wrongPoemIds
          : const <String>[],
      excludePoemIds: _mode.isCareer
          ? _store.masteredPoemIds
          : const <String>{},
      practicedIds: _store.practicedEntryIds,
      masteredIds: _store.masteredEntryIds,
      careerMode: _mode.isCareer,
    );

    if (session.questions.isEmpty) {
      _toast(_mode.isCareer ? '当前范围内条目已全部掌握，去学习模式调整或重置生涯' : '当前范围出不了题，换个范围试试');
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuizPage(
          session: session,
          store: _store,
          onFinish: (s) => _store.recordSession(
            score: s.score,
            answered: s.index + 1,
            correct: s.correctCount,
            wrongIds: s.wrongPoemIds,
            clearedIds: s.clearedPoemIds,
            practicedIds: s.practicedPoemIds,
            careerMode: s.careerMode,
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 设置页：出生年月与生涯重置都收在这里。
  Future<void> _openSettings() async {
    // 账号入口由根壳注入；独立构造的测试页面没有 account，仍可离线打开设置。
    final account = widget.account;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          store: _store,
          topic: widget.topic,
          profile: widget.profile,
          account: account ?? AccountService(),
          stores: widget.stores ?? <String, ProgressStore>{},
          topics: widget.topics ?? kTopics,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // store 是 ChangeNotifier：掌握数、错题数等统计靠它刷新。
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) => _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    return Scaffold(
      body: PaperBackground(
        child: SafeArea(
          // AdaptiveBuilder 必须在 ContentFrame 外侧：内侧量到的是限宽减
          // 内边距后的宽度（840-40=800 < 840），平板上会误判成 medium。
          child: AdaptiveBuilder(
            builder: (context, size) {
              final frame = ContentFrame(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: size.isExpanded
                    // 宽屏：标题与页签钉在顶部，玩法簇（范围/关卡、玩法、
                    // 开始按钮、学习与错题本入口、页脚）整体在剩余空间
                    // 垂直居中——留白对称，构图是有意的，不再贴顶或断成
                    // 两截。簇超高时内部滚动，页签始终可见。
                    ? _wideHomeBody(context)
                    : LayoutBuilder(
                        builder: (context, constraints) => SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          // 常规窗口没有可滚动距离；只有短屏或大字体才滚动。
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: _homeColumn(
                              context,
                              viewportHeight: constraints.maxHeight,
                            ),
                          ),
                        ),
                      ),
              );
              return frame;
            },
          ),
        ),
      ),
    );
  }

  Widget _wideHomeBody(BuildContext context) {
    final isBoard = widget.topic.isBoardGame;
    final aboveLevel = !isBoard && _plan.aboveLevel;
    final roomy = MediaQuery.sizeOf(context).height >= 1000;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TitleBlock(
          store: _store,
          topic: widget.topic,
          onSettings: _openSettings,
          onPlaySudoku: _onPlaySudoku,
          onExitSudoku: _onExitSudoku,
        ),
        const SizedBox(height: 14),
        _TopicTabs(
          currentTopic: widget.topic,
          topics: widget.topics ?? kTopics,
          isTopicLocked: _isBlocked,
          onSelectGroup: _onSelectGroup,
          onSelectTopic: _onSelectTopic,
        ),
        const SizedBox(height: 16),
        Expanded(
          // 整页不滚动：标题与两级页签已在 Column 顶部钉住，这里用 Center
          // 把玩法簇放进剩余空间正中；只有簇本身高于剩余空间时，才让
          // SingleChildScrollView 在簇内部滚动，避免出现页面级滚动条
          // 和「标题与玩法之间一大片空白、玩法簇偏下」。
          child: Center(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: isBoard
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _SudokuStages(
                          store: _store,
                          selected: _difficulty,
                          onSelect: (d) => setState(() => _difficulty = d),
                          horizontal: true,
                        ),
                        SizedBox(height: roomy ? 28 : 20),
                        PrimaryButton(
                          label: '开始${_difficulty.title}',
                          icon: Icons.play_arrow_rounded,
                          onPressed: _start,
                        ),
                        SizedBox(height: roomy ? 18 : 14),
                        Center(
                          child: Text(
                            '离线可玩 · 共 ${SudokuDifficulty.values.length} 档',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.inkFaint,
                              letterSpacing: 0.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          flex: 44,
                          child: aboveLevel
                              ? _LevelNotice(
                                  plan: _plan, topic: widget.topic)
                              : widget.topic.graded
                                  ? _ScopeCard(
                                      plan: _plan,
                                      topic: widget.topic,
                                      onTap: _pickScope,
                                    )
                                  : _TopicIntro(topic: widget.topic),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          flex: 56,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              // stretch 让三张卡强制等高：卡片内容行数不同
                              // 时，默认居中会让选中卡比邻居矮一截，选中态
                              // 看起来像被压下去了。
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    for (final mode
                                        in GameMode.values) ...<Widget>[
                                      Expanded(
                                        child: _ModeChip(
                                          mode: mode,
                                          topic: widget.topic,
                                          selected: mode == _mode,
                                          onTap: () =>
                                              setState(() => _mode = mode),
                                          wide: true,
                                          roomy: roomy,
                                        ),
                                      ),
                                      if (mode != GameMode.values.last)
                                        const SizedBox(width: 12),
                                    ],
                                  ],
                                ),
                              ),
                              SizedBox(height: roomy ? 28 : 20),
                              PrimaryButton(
                                label: aboveLevel
                                    ? '本科目高于当前学龄'
                                    : (_mode.isCareer
                                        ? '开始生涯'
                                        : '开始答题'),
                                icon: aboveLevel
                                    ? Icons.lock_outline
                                    : Icons.play_arrow_rounded,
                                onPressed: aboveLevel ? null : _start,
                              ),
                              SizedBox(height: roomy ? 18 : 14),
                              _SecondaryEntries(
                                store: _store,
                                topic: widget.topic,
                              ),
                              SizedBox(height: roomy ? 24 : 20),
                              Center(
                                child: Text(
                                  '共 ${widget.topic.entries.length} ${widget.topic.unit} · '
                                  '已掌握 ${_store.masteredPoemIds.length} · 离线可玩',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: AppColors.inkFaint,
                                    letterSpacing: 0.5,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }

  /// 窄屏首页主体：整列可滚动（含标题与页签）。宽屏走 [_wideHomeBody] 的双栏。
  Widget _homeColumn(
    BuildContext context, {
    required double viewportHeight,
  }) {
    final isBoard = widget.topic.isBoardGame;
    // 当前科目整体高于推算学龄（如一年级停在文学常识）：不出题，只说明原因。
    final aboveLevel = !isBoard && _plan.aboveLevel;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TitleBlock(
          store: _store,
          topic: widget.topic,
          onSettings: _openSettings,
          onPlaySudoku: _onPlaySudoku,
          onExitSudoku: _onExitSudoku,
        ),
        const SizedBox(height: 14),
        _TopicTabs(
          currentTopic: widget.topic,
          topics: widget.topics ?? kTopics,
          isTopicLocked: _isBlocked,
          onSelectGroup: _onSelectGroup,
          onSelectTopic: _onSelectTopic,
        ),
        const SizedBox(height: 16),
        if (isBoard)
          _SudokuStages(
            store: _store,
            selected: _difficulty,
            onSelect: (d) => setState(() => _difficulty = d),
            horizontal: false,
          )
        else ...<Widget>[
          if (aboveLevel)
            _LevelNotice(plan: _plan, topic: widget.topic)
          else if (widget.topic.graded)
            _ScopeCard(
              plan: _plan,
              topic: widget.topic,
              onTap: _pickScope,
            )
          else
            _TopicIntro(topic: widget.topic),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              for (final mode in GameMode.values) ...<Widget>[
                Expanded(
                  child: _ModeChip(
                    mode: mode,
                    topic: widget.topic,
                    selected: mode == _mode,
                    onTap: () => setState(() => _mode = mode),
                  ),
                ),
                if (mode != GameMode.values.last) const SizedBox(width: 8),
              ],
            ],
          ),
        ],
        // 主操作紧跟选择项。
        const SizedBox(height: 20),
        PrimaryButton(
          label: isBoard
              ? '开始${_difficulty.title}'
              : aboveLevel
              ? '本科目高于当前学龄'
              : (_mode.isCareer ? '开始生涯' : '开始答题'),
          icon: isBoard
              ? Icons.play_arrow_rounded
              : aboveLevel
              ? Icons.lock_outline
              : Icons.play_arrow_rounded,
          onPressed: aboveLevel ? null : _start,
        ),
        if (!isBoard) ...<Widget>[
          const SizedBox(height: 12),
          _SecondaryEntries(store: _store, topic: widget.topic),
        ],
        SizedBox(height: viewportHeight > 620 ? 12 : 0),
        Center(
          child: Text(
            isBoard
                ? '离线可玩 · 共 ${SudokuDifficulty.values.length} 档'
                : '共 ${widget.topic.entries.length} ${widget.topic.unit} · '
                      '已掌握 ${_store.masteredPoemIds.length} · 离线可玩',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.inkFaint,
              letterSpacing: 0.5,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

/// 玩法配置。放在这里而不是散落在 UI 里，方便后续调参。
///
/// 副标题里的 `{name}` 按当前科目替换——诗词说「答对的诗」，数学说「答对的数学」。
/// 保留替换能力：说明文案里可能再引入科目名，不必改调用处。
enum GameMode {
  quick(
    title: '快问快答',
    // 与另两张卡一样按语义分行：三张卡的说明都是「题数＋两行说明」，
    // 等高拉伸后视觉节奏才统一。单行会让这张卡的说明上方多出空白。
    subtitle: '各题型\n随机出',
    icon: Icons.bolt_outlined,
    count: 10,
  ),
  review(
    title: '错题重练',
    subtitle: '从错题本里挑题\n答对即移出',
    icon: Icons.history_edu_outlined,
    count: 10,
    useWrongBook: true,
  ),
  career(
    title: '生涯模式',
    // 每段都在卡片宽度内放得下，不靠系统折行——「答对的诗词不再出现」这种
    // 长句会被折成「不再」「出现」两行，句意被拆开。
    subtitle: '答对的不再出现\n逐步通关全库',
    icon: Icons.military_tech_outlined,
    count: 15,
    isCareer: true,
  );

  const GameMode({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.count,
    this.useWrongBook = false,
    this.isCareer = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final int count;
  final bool useWrongBook;
  final bool isCareer;

  /// 按科目替换占位符。用科目名而不是 unit：数学的 unit 是「题」，
  /// 「答对的题不再出现」太泛，不如「答对的数学」明确。
  String subtitleFor(Topic topic) => subtitle.replaceAll('{name}', topic.name);
}

/// 科目导航：一级是三个学科组（语文/数学/英语），二级是该组内的子科目。
///
/// 数独偏游戏，不在这里——它的「玩数独」入口在标题区独立按钮上。切科由根壳
/// 换存档。
///
/// 一级用底部细线 + 朱红短横。二级科目多（语文 8 个），挤一行每个只剩约 40dp
/// 读不清，改用**块状方格**：`Wrap` 自动换行，每块带描边、选中填朱红。
class _TopicTabs extends StatelessWidget {
  const _TopicTabs({
    required this.currentTopic,
    required this.topics,
    required this.isTopicLocked,
    required this.onSelectGroup,
    required this.onSelectTopic,
  });

  final Topic currentTopic;
  final List<Topic> topics;

  /// 该子科目是否高于学龄（置灰不可点）。判断逻辑留在 `_HomePageState`——
  /// 它才拿得到每个科目自己的存档范围。
  final bool Function(Topic topic) isTopicLocked;
  final void Function(String groupId) onSelectGroup;
  final void Function(Topic topic) onSelectTopic;

  @override
  Widget build(BuildContext context) {
    // 数独不挂学科组（group == 'other'）：一级三组与二级块都不该出现在它的
    // 首页上，否则数独页顶栏会挂着「语文 / 数学 / 英语」三组却一个都没选中。
    // 只留在页脚渲染一条分隔线，保持标题区与主体之间的视觉停顿。
    final inGroup = kSubjectGroups.any((g) => g.id == currentTopic.group);
    if (!inGroup) {
      return const Divider(color: AppColors.line, height: 1);
    }
    // 当前组的子科目，只有多科目组才渲染二级块。
    final groupTopics = topics.where((t) => t.group == currentTopic.group).toList();
    final showSubTabs = groupTopics.length > 1;

    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              for (final group in kSubjectGroups) ...<Widget>[
                Expanded(
                  child: _NavTab(
                    label: group.name,
                    selected: currentTopic.group == group.id,
                    onTap: () => onSelectGroup(group.id),
                  ),
                ),
              ],
            ],
          ),
          if (showSubTabs)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 12),
              child: _TopicGrid(
                topics: groupTopics,
                currentTopic: currentTopic,
                isTopicLocked: isTopicLocked,
                onSelectTopic: onSelectTopic,
              ),
            ),
        ],
      ),
    );
  }
}

/// 二级子科目的固定四列网格。
///
/// **不能用 `Wrap`**：宽屏时每个块没有宽度约束，`Wrap` 会让它们各自占满
/// 一整行——语文 8 个子科目就变成 8 条全宽色块，把下方范围卡与玩法卡挤出
/// 屏幕（1280×800 实测）。这里按行切分并显式等分宽度，窄屏宽屏都是四列。
///
/// 每行最多四个：语文 8 个正好两行；将来某组只有 5 个，第二行也只有 1 个，
/// 不会拉伸成一个超宽块。
class _TopicGrid extends StatelessWidget {
  const _TopicGrid({
    required this.topics,
    required this.currentTopic,
    required this.isTopicLocked,
    required this.onSelectTopic,
  });

  final List<Topic> topics;
  final Topic currentTopic;
  final bool Function(Topic topic) isTopicLocked;
  final void Function(Topic topic) onSelectTopic;

  static const int _columns = 4;
  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 600;
        final cellWidth =
            (constraints.maxWidth - _gap * (_columns - 1)) / _columns;
        final rows = <List<Topic>>[
          for (var i = 0; i < topics.length; i += _columns)
            topics.sublist(i, math.min(i + _columns, topics.length)),
        ];
        return Column(
          children: <Widget>[
            for (var r = 0; r < rows.length; r++) ...<Widget>[
              if (r > 0) const SizedBox(height: _gap),
              Row(
                children: <Widget>[
                  for (var c = 0; c < rows[r].length; c++) ...<Widget>[
                    if (c > 0) const SizedBox(width: _gap),
                    SizedBox(
                      width: cellWidth,
                      child: _TopicChip(
                        label: rows[r][c].displayTabLabel,
                        selected: rows[r][c].id == currentTopic.id,
                        // 高于学龄的子科目置灰不可点：一年级点进
                        // 文学常识（题库 7-9 年级）只会出超纲题。
                        locked: isTopicLocked(rows[r][c]),
                        onTap: () => onSelectTopic(rows[r][c]),
                        compact: narrow,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 二级子科目的块状方格。选中时朱红底 + 白字，未选中是宣纸卡片底 + 细描边。
///
/// [compact]（窄屏）压到 44dp 高、字号 14、内边距收紧，为的是让语文 8 个
/// 子科目两行排完——首页整页不滚动是硬约束。宽屏回到 48dp 触控目标。
///
/// [locked] 表示该科目高于推算学龄：压成淡底淡字、不可点。用 `IgnorePointer`
/// 而不是把 `onTap` 传 null——`InkWell` 在 `onTap` 为空时连水波纹都没有，
/// 块看起来像坏了；这里是刻意保留形状、只拒绝响应。
class _TopicChip extends StatelessWidget {
  const _TopicChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.locked = false,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool locked;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      enabled: !locked,
      child: IgnorePointer(
        ignoring: locked,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(9),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              constraints: BoxConstraints(minHeight: compact ? 44 : 48),
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 4 : 16,
                vertical: compact ? 6 : 8,
              ),
              decoration: BoxDecoration(
                color: locked
                    ? AppColors.paper
                    : selected
                    ? AppColors.seal
                    : AppColors.card,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: locked
                      ? AppColors.line
                      : selected
                      ? AppColors.seal
                      : AppColors.line,
                  width: 1,
                ),
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 14 : 15,
                  fontWeight: selected && !locked
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: locked
                      ? AppColors.inkFaint
                      : selected
                      ? AppColors.card
                      : AppColors.inkSoft,
                  letterSpacing: compact ? 1 : 2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一级学科组的 tab 单项：底部细线 + 当前组朱红短横。
class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            alignment: Alignment.center,
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? AppColors.seal : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? AppColors.ink : AppColors.inkSoft,
                letterSpacing: 2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.store,
    required this.topic,
    required this.onSettings,
    required this.onPlaySudoku,
    required this.onExitSudoku,
  });

  final ProgressStore store;
  final Topic topic;
  final VoidCallback onSettings;
  final VoidCallback onPlaySudoku;
  final VoidCallback onExitSudoku;

  /// 已解锁的档数，数独统计里用。
  String get _unlockedCount {
    var n = 0;
    for (final level in SudokuDifficulty.values) {
      final prev = level.previous;
      if (prev == null || store.clearedOf(prev.name) >= level.unlockAfter) {
        n++;
      } else {
        break;
      }
    }
    return '$n / ${SudokuDifficulty.values.length}';
  }

  /// 标题区右侧的动作 chip：学科页是「玩数独」，数独页是「去学习」。
  /// 同款样式，两个方向互为镜像。
  Widget _titleAction({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppMetric.radiusChip),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.sealSoft,
            borderRadius: BorderRadius.circular(AppMetric.radiusChip),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 18, color: AppColors.seal),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.seal,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    topic.quizTitle,
                    style: serif(32, weight: FontWeight.w700, spacing: 4),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    topic.tagline,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.inkSoft,
                      letterSpacing: 1,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            ...<Widget>[
              const SizedBox(width: 8),
              if (!topic.isBoardGame)
                _titleAction(
                  // 保留「玩数独」而非「数独」：数独页的标题本身就是
                  // 「数独」，入口与标题同名会让读屏与测试都分不清。
                  label: '玩数独',
                  icon: Icons.grid_view_outlined,
                  onTap: onPlaySudoku,
                )
              else
                // 数独不挂学科组，一级 tab 在数独首页不渲染——这颗 chip 是
                // 唯一的切科出口，没有它进了数独就只能杀进程退出。
                _titleAction(
                  label: '去学习',
                  icon: Icons.auto_stories_outlined,
                  onTap: onExitSudoku,
                ),
            ],
            // 书本图标入口已删除：它和底部的「学习模式」去的是同一页，
            // 重复入口只会让儿童多一次误点。设置保留独立图标。
            IconButton(
              onPressed: onSettings,
              icon: const Icon(Icons.settings_outlined, size: 24),
              color: AppColors.inkSoft,
              tooltip: '设置',
            ),
          ],
        ),
        if (!store.isEmpty) ...<Widget>[
          const SizedBox(height: 12),
          topic.isBoardGame
              // 数独记的是各档完成局数，没有错题本与正确率。
              ? Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: <Widget>[
                    _MiniStat(
                      label: '已完成',
                      value:
                          '${SudokuDifficulty.values.fold<int>(0, (sum, d) => sum + store.clearedOf(d.name))} 局',
                    ),
                    _MiniStat(label: '已解锁', value: _unlockedCount),
                  ],
                )
              : Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: <Widget>[
                    _MiniStat(label: '最高分', value: '${store.bestScore}'),
                    _MiniStat(
                      label: '总正确率',
                      value: '${(store.accuracy * 100).round()}%',
                    ),
                    _MiniStat(
                      label: '错题本',
                      value: '${store.wrongPoemIds.length}',
                    ),
                  ],
                ),
        ],
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        text: '$label ',
        style: const TextStyle(fontSize: 12, color: AppColors.inkSoft),
        children: <InlineSpan>[
          TextSpan(
            text: value,
            style: serif(14, weight: FontWeight.w700, spacing: 0),
          ),
        ],
      ),
    );
  }
}

/// 练习范围卡：展示当前范围、难度与题池构成，点击打开选择面板。
///
/// 与旧版只读学龄卡的区别：推荐学龄只是默认值，这里可以直接升档挑战、
/// 降档巩固、叠加课外拓展或改为全库。
class _ScopeCard extends StatelessWidget {
  const _ScopeCard({
    required this.plan,
    required this.topic,
    required this.onTap,
  });

  final PracticePlan plan;
  final Topic topic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppMetric.radiusCard),
        child: InkCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.sealSoft,
                      borderRadius: BorderRadius.circular(AppMetric.radiusChip),
                    ),
                    child: Icon(_icon, size: 21, color: AppColors.seal),
                  ),
                  const SizedBox(width: 12),
                  // 标题自己占满剩余宽度、允许折两行：「跟随推荐 · 1-3 年级
                  // 起步」在宽屏左栏里换行是对的，硬挤成一行会把「起步」甩到
                  // 第二行更难看。次级信息与「调整」放下面单独一行。
                  Expanded(
                    child: Text(
                      plan.label,
                      maxLines: 2,
                      style: serif(18, weight: FontWeight.w600, spacing: 1),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      _summary,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.inkSoft,
                        height: 1.45,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '调整',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.seal,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Icon(Icons.chevron_right,
                            size: 20, color: AppColors.seal),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData get _icon => switch (plan.scope.kind) {
    ScopeKind.extensionOnly => Icons.auto_stories_outlined,
    ScopeKind.all || ScopeKind.textbook => Icons.library_books_outlined,
    _ => Icons.school_outlined,
  };

  /// 让「范围 = 题池」在界面上可见：本档多少、回顾多少、拓展多少。
  ///
  /// 未设置出生年月时给出两句完整短句，中间用换行钉住断点——原文
  /// 「未设置出生年月 · 暂按 1-3 年级起步，点这里可调整范围」在窄栏里会被
  /// 折成「…点／这里可调整范围」，动宾短语从中间断开。
  String get _summary {
    if (plan.needsBirthHint) {
      return '未设置出生年月\n暂按 1-3 年级起步';
    }
    final own = plan.targetGrade == null
        ? 0
        : topic.entries.where((e) => e.grade == plan.targetGrade).length;
    final review = plan.curriculumPoolSize - own;
    final parts = <String>[
      if (own > 0) '本档 $own',
      if (review > 0) '回顾 $review',
      if (plan.extensionPoolSize > 0) '拓展 ${plan.extensionPoolSize}',
    ];
    return '${plan.tier.title} · 共 ${plan.poolSize} ${topic.unit}'
        '${parts.isEmpty ? '' : ' · ${parts.join(' · ')}'}';
  }
}

/// 范围与难度选择面板。
///
/// 三块：范围（推荐/年级/区间/拓展/全库）、拓展层叠加、低年级回顾强度，以及
/// 与之正交的难度策略（轻松/标准/挑战）。确认后由首页写回该科目的存档。
class _ScopeSheet extends StatefulWidget {
  const _ScopeSheet({
    required this.scope,
    required this.tier,
    required this.topic,
    required this.recommendation,
  });

  final PracticeScope scope;
  final ChallengeTier tier;
  final Topic topic;
  final GradeRecommendation recommendation;

  @override
  State<_ScopeSheet> createState() => _ScopeSheetState();
}

class _ScopeSheetState extends State<_ScopeSheet> {
  late PracticeScope _scope = widget.scope;
  late ChallengeTier _tier = widget.tier;

  Topic get _topic => widget.topic;

  /// 题库里真实存在的最低教材年级，决定年级 chip 的下沿。
  ///
  /// 文学常识题库是 7-9 年级，从一年级列到九年级会给出四个永远出不了题的
  /// 年级按钮（选了一年级等于空池）。只列题库真实覆盖的区间。
  int get _minGrade => _topic.minSchoolGrade ?? 1;

  /// 题库里真实存在的最高 1~9 年级，决定年级 chip 的数量。
  int get _maxGrade => _topic.maxSchoolGrade ?? 1;

  PracticePlan get _preview => resolvePracticePlan(
    scope: _scope,
    entries: _topic.entries,
    recommendation: widget.recommendation,
    tier: _tier,
  );

  void _selectGrade(int grade) {
    setState(
      () => _scope = PracticeScope.grade(grade).copyWith(
        includeExtension: _scope.includeExtension,
        review: _scope.review,
      ),
    );
  }

  void _selectKind(ScopeKind kind) {
    setState(() {
      _scope = switch (kind) {
        ScopeKind.recommended => PracticeScope.recommended.copyWith(
          includeExtension: _scope.includeExtension,
          review: _scope.review,
        ),
        ScopeKind.extensionOnly => PracticeScope.extensionOnly,
        ScopeKind.all => PracticeScope.all,
        // 切到区间时保留当前上下沿，避免没有值。
        ScopeKind.range => PracticeScope.range(
          (_scope.from ?? _minGrade).clamp(_minGrade, _maxGrade),
          (_scope.to ?? _maxGrade).clamp(_minGrade, _maxGrade),
        ).copyWith(review: _scope.review),
        ScopeKind.grade => PracticeScope.grade(
          (_scope.to ?? _maxGrade).clamp(_minGrade, _maxGrade),
        ),
        ScopeKind.textbook => PracticeScope.textbook,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final showReview = _scope.isCurriculum;
    final showExtension = _scope.isCurriculum && _topic.hasExtension;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      decoration: const BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Text(
                    '练习范围',
                    style: serif(19, weight: FontWeight.w600, spacing: 3),
                  ),
                  const Spacer(),
                  Text(
                    '推荐：${widget.recommendation.title}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.inkFaint,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                widget.recommendation.subtitle,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.inkSoft,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _PickChip(
                    label: '跟随推荐',
                    selected: _scope.kind == ScopeKind.recommended,
                    onTap: () => _selectKind(ScopeKind.recommended),
                  ),
                  for (var g = _minGrade; g <= _maxGrade; g++)
                    _PickChip(
                      label: _gradeLabel(g),
                      selected:
                          _scope.kind == ScopeKind.grade && _scope.to == g,
                      onTap: () => _selectGrade(g),
                    ),
                  _PickChip(
                    label: '区间',
                    selected: _scope.kind == ScopeKind.range,
                    onTap: () => _selectKind(ScopeKind.range),
                  ),
                  if (_topic.hasExtension)
                    _PickChip(
                      label: '仅拓展',
                      selected: _scope.kind == ScopeKind.extensionOnly,
                      onTap: () => _selectKind(ScopeKind.extensionOnly),
                    ),
                  _PickChip(
                    label: '全库',
                    selected: _scope.kind == ScopeKind.all,
                    onTap: () => _selectKind(ScopeKind.all),
                  ),
                ],
              ),
              if (_scope.kind == ScopeKind.range) ...<Widget>[
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Text(
                      '从',
                      style: TextStyle(fontSize: 13, color: AppColors.inkSoft),
                    ),
                    _gradeDropdown(
                      value: (_scope.from ?? _minGrade).clamp(_minGrade, _maxGrade),
                      onChanged: (v) => setState(
                        () => _scope = PracticeScope.range(
                          v,
                          (_scope.to ?? _maxGrade).clamp(v, _maxGrade),
                        ).copyWith(review: _scope.review),
                      ),
                    ),
                    Text(
                      '到',
                      style: TextStyle(fontSize: 13, color: AppColors.inkSoft),
                    ),
                    _gradeDropdown(
                      value: (_scope.to ?? _maxGrade).clamp(_minGrade, _maxGrade),
                      onChanged: (v) => setState(
                        () => _scope = PracticeScope.range(
                          (_scope.from ?? _minGrade).clamp(_minGrade, v),
                          v,
                        ).copyWith(review: _scope.review),
                      ),
                    ),
                  ],
                ),
              ],
              if (showExtension) ...<Widget>[
                const SizedBox(height: 8),
                SwitchListTile(
                  value: _scope.includeExtension,
                  onChanged: (v) => setState(
                    () => _scope = _scope.copyWith(includeExtension: v),
                  ),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '叠加课外拓展',
                    style: serif(14, weight: FontWeight.w600, spacing: 1),
                  ),
                  subtitle: const Text(
                    '在教材范围之外少量混入课外名篇',
                    style: TextStyle(fontSize: 11, color: AppColors.inkFaint),
                  ),
                ),
              ],
              if (showReview) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  '回顾低年级',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.inkSoft,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final r in ReviewMode.values)
                      _PickChip(
                        label: switch (r) {
                          ReviewMode.off => '只练本档',
                          ReviewMode.standard => '标准回顾',
                          ReviewMode.reinforced => '加强回顾',
                        },
                        selected: _scope.review == r,
                        onTap: () =>
                            setState(() => _scope = _scope.copyWith(review: r)),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              const Divider(color: AppColors.line, height: 1),
              const SizedBox(height: 16),
              Text(
                '难度',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.inkSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              for (final t in ChallengeTier.values) ...<Widget>[
                _TierTile(
                  tier: t,
                  selected: _tier == t,
                  onTap: () => setState(() => _tier = t),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 6),
              Text(
                '可出 ${preview.poolSize} ${_topic.unit} · ${preview.optionCount} 个选项',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.inkFaint,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              PrimaryButton(
                label: '应用',
                icon: Icons.check,
                onPressed: () =>
                    Navigator.of(context).pop((scope: _scope, tier: _tier)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _gradeLabel(int g) => switch (g) {
    1 => '一',
    2 => '二',
    3 => '三',
    4 => '四',
    5 => '五',
    6 => '六',
    7 => '七',
    8 => '八',
    _ => '九',
  };

  Widget _gradeDropdown({
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: DropdownButton<int>(
        value: value,
        underline: const SizedBox.shrink(),
        style: serif(15, spacing: 1),
        items: <DropdownMenuItem<int>>[
          for (var g = _minGrade; g <= _maxGrade; g++)
            DropdownMenuItem<int>(value: g, child: Text('$g 年级')),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

/// 单选 chip：范围/回顾用。
class _PickChip extends StatelessWidget {
  const _PickChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.seal : AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: selected ? AppColors.seal : AppColors.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: selected ? Colors.white : AppColors.inkSoft,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                letterSpacing: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 难度策略选项：标题 + 一句说明，与玩法卡同样的视觉。
class _TierTile extends StatelessWidget {
  const _TierTile({
    required this.tier,
    required this.selected,
    required this.onTap,
  });

  final ChallengeTier tier;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: InkCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          borderColor: selected ? AppColors.seal : null,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tier.title,
                      style: serif(15, weight: FontWeight.w600, spacing: 2),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tier.remark,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? AppColors.seal : AppColors.line,
                    width: selected ? 5 : 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 只有单一年级内容的科目（数学）用这一段替代学龄选择器。
class _TopicIntro extends StatelessWidget {
  const _TopicIntro({required this.topic});

  final Topic topic;

  @override
  Widget build(BuildContext context) {
    return InkCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '共 ${topic.entries.length} ${topic.unit} · 每题 1 分',
            style: serif(13, weight: FontWeight.w600, spacing: 1),
          ),
          const SizedBox(height: 6),
          Text(
            topic.intro,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.inkSoft,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// 「本科目高于当前学龄」提示卡，替代练习范围卡。
///
/// 出现条件由 [PracticePlan.aboveLevel] 决定：题库最低年级都高于推算学龄时
/// （一年级读文学常识），这里说明为什么不让开局，并给出可操作的去处。不给
/// 「强制开始」入口——默认体验应当是适龄内容，确有需要可在设置页改生日。
class _LevelNotice extends StatelessWidget {
  const _LevelNotice({required this.plan, required this.topic});

  final PracticePlan plan;
  final Topic topic;

  @override
  Widget build(BuildContext context) {
    final lowest = plan.lowestGrade;
    return InkCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.lock_outline, size: 16, color: AppColors.seal),
              const SizedBox(width: 6),
              Text(
                '高于当前学龄',
                style: serif(14, weight: FontWeight.w600, spacing: 2),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            lowest == null
                ? '「${topic.name}」没有适合当前学龄的条目。'
                : '「${topic.name}」的内容从${gradeChinese(lowest)}年级开始，'
                      '当前学龄暂无适合的条目。',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.inkSoft,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '换个科目就行；确实想练，可在设置里调整出生年月。',
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.inkFaint,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// 数独关卡：窄屏五档竖排；宽屏一行五张竖版卡，不再把横条拉满整屏。
///
/// 逐级解锁的规则放在 [SudokuDifficulty.unlockedBy]，这里只负责展示与选择。
class _SudokuStages extends StatelessWidget {
  const _SudokuStages({
    required this.store,
    required this.selected,
    required this.onSelect,
    this.horizontal = false,
  });

  final ProgressStore store;
  final SudokuDifficulty selected;
  final ValueChanged<SudokuDifficulty> onSelect;

  /// 宽屏形态：五档一行排开。
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    if (!horizontal) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final level in SudokuDifficulty.values) ...<Widget>[
            _StageCard(
              level: level,
              store: store,
              selected: level == selected,
              onTap: () => onSelect(level),
            ),
            const SizedBox(height: 8),
          ],
        ],
      );
    }
    // stretch 需要确定的交叉轴高度：外层松约束（居中簇）里必须先由
    // IntrinsicHeight 量出五张卡的最高者，否则直接抛 infinite height。
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final level in SudokuDifficulty.values) ...<Widget>[
            Expanded(
              child: _StageCard(
                level: level,
                store: store,
                selected: level == selected,
                onTap: () => onSelect(level),
                vertical: true,
              ),
            ),
            if (level != SudokuDifficulty.values.last) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.level,
    required this.store,
    required this.selected,
    required this.onTap,
    this.vertical = false,
  });

  final SudokuDifficulty level;
  final ProgressStore store;
  final bool selected;
  final VoidCallback onTap;

  /// 宽屏形态：徽标、档名、进度与选中点自上而下排。
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final previous = level.previous;
    final prevCleared = previous == null ? 0 : store.clearedOf(previous.name);
    final unlocked = level.unlockedBy(prevCleared);
    final cleared = store.clearedOf(level.name);
    final best = store.bestSecondsOf(level.name);

    final subtitle = unlocked
        ? (cleared == 0
              ? level.remark
              : '已完成 $cleared 局${best == null ? '' : ' · 最快 ${best ~/ 60 > 0 ? '${best ~/ 60} 分 ' : ''}${best % 60} 秒'}')
        : '完成${previous!.title} $prevCleared/${level.unlockAfter} 局解锁';

    final badge = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: unlocked ? AppColors.sealSoft : AppColors.paperDeep,
        borderRadius: BorderRadius.circular(9),
      ),
      child: unlocked
          ? Text(
              '${level.index + 1}',
              style: serif(
                16,
                color: AppColors.seal,
                weight: FontWeight.w700,
                spacing: 0,
              ),
            )
          : const Icon(
              Icons.lock_outline,
              size: 17,
              color: AppColors.inkFaint,
            ),
    );

    final dot = unlocked
        ? Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppColors.seal : AppColors.line,
                width: selected ? 5 : 1.4,
              ),
            ),
          )
        : const SizedBox(height: 18);

    return Opacity(
      opacity: unlocked ? 1 : 0.75,
      child: Semantics(
        button: unlocked,
        enabled: unlocked,
        selected: selected,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: unlocked ? onTap : null,
            borderRadius: BorderRadius.circular(12),
            child: InkCard(
              padding: vertical
                  ? const EdgeInsets.symmetric(horizontal: 10, vertical: 14)
                  : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              borderColor: selected ? AppColors.seal : null,
              child: vertical
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        badge,
                        const SizedBox(height: 8),
                        Text(
                          level.title,
                          textAlign: TextAlign.center,
                          style: serif(
                            15,
                            weight: FontWeight.w600,
                            spacing: 2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.inkSoft,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        dot,
                      ],
                    )
                  : Row(
                      children: <Widget>[
                        badge,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                level.title,
                                style: serif(
                                  15,
                                  weight: FontWeight.w600,
                                  spacing: 2,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.inkSoft,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (unlocked) dot,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 玩法选择：窄屏是横排三个紧凑 chip；宽屏加高并亮出各玩法的一句话说明，
/// 超高竖屏（roomy）再放大一档触控与字号。
class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.mode,
    required this.topic,
    required this.selected,
    required this.onTap,
    this.wide = false,
    this.roomy = false,
  });

  final GameMode mode;
  final Topic topic;
  final bool selected;
  final VoidCallback onTap;

  /// 宽屏形态：加高、展示题数 + 副标题。
  final bool wide;

  /// 宽屏且屏幕高（平板竖屏）：再放大一档。
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            // stretch 拉伸后高度由 Row 决定；width 未定，minHeight 只是
            // 兜底下限（单张卡单独渲染时的最小高度）。
            constraints: BoxConstraints(
              minHeight: roomy ? 148 : (wide ? 132 : 92),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 12 : 8,
              vertical: wide ? 14 : 12,
            ),
            decoration: BoxDecoration(
              color: selected ? AppColors.sealSoft : AppColors.card,
              borderRadius: BorderRadius.circular(AppMetric.radiusChip),
              border: Border.all(
                color: selected ? AppColors.seal : AppColors.lineStrong,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              // 宽屏下外层 IntrinsicHeight + stretch 要把三张卡拉到同高，
              // mainAxisSize.min 会让 Column 只取内容高度、不跟着拉伸。
              mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  mode.icon,
                  size: roomy ? 26 : (wide ? 24 : 22),
                  color: selected ? AppColors.seal : AppColors.inkSoft,
                ),
                SizedBox(height: roomy ? 10 : (wide ? 8 : 6)),
                Text(
                  mode.title,
                  textAlign: TextAlign.center,
                  style: serif(
                    roomy ? 17 : (wide ? 17 : 15),
                    weight: FontWeight.w600,
                    spacing: 1,
                    color: selected ? AppColors.seal : AppColors.ink,
                  ),
                ),
                SizedBox(height: roomy ? 7 : (wide ? 6 : 4)),
                // 宽屏双栏后玩法卡只有约 1/3 栏宽。题数单独一行，说明用
                // `\n` 钉住断点（见 GameMode 的 subtitle），避免「10 题 ·
                // 各题型」「随机出」这种把句意拆开的折行。
                if (wide)
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '${mode.count} 题',
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.inkFaint,
                            height: 1.4,
                          ),
                        ),
                        Text(
                          mode.subtitleFor(topic),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.inkSoft,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Text(
                    '${mode.count} 题',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.inkSoft,
                      height: 1.4,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 学习模式与错题本入口。
class _SecondaryEntries extends StatelessWidget {
  const _SecondaryEntries({required this.store, required this.topic});

  final ProgressStore store;
  final Topic topic;

  @override
  Widget build(BuildContext context) {
    final wrongCount = store.wrongPoemIds.length;
    final mastered = store.masteredPoemIds.length;

    return Row(
      children: <Widget>[
        Expanded(
          child: _EntryButton(
            icon: Icons.menu_book_outlined,
            label: '学习模式',
            badge: mastered > 0 ? '已掌握 $mastered' : '看全库',
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StudyPage(store: store, topic: topic),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _EntryButton(
            icon: Icons.assignment_late_outlined,
            label: '错题本',
            badge: wrongCount > 0 ? '$wrongCount ${topic.unit}' : '空',
            onTap: wrongCount == 0
                ? null
                : () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            WrongBookPage(store: store, topic: topic),
                      ),
                    );
                  },
          ),
        ),
      ],
    );
  }
}

class _EntryButton extends StatelessWidget {
  const _EntryButton({
    required this.icon,
    required this.label,
    required this.badge,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppMetric.radiusCard),
          child: InkCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            // 禁用卡的描边降一档：与可点的「学习模式」用同强度描边时，
            // 只能靠一个「空」字判断它不能点。
            borderColor: enabled ? null : AppColors.line,
            child: Row(
              children: <Widget>[
                Icon(
                  icon,
                  size: 22,
                  color: enabled ? AppColors.seal : AppColors.disabledText,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          color: enabled ? AppColors.ink : AppColors.disabledText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        badge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: enabled
                              ? AppColors.inkSoft
                              : AppColors.disabledText,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
