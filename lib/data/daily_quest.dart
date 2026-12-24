import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 全局每日任务（打卡）：所有科目合并累计当日答题数，达到目标即视为打卡。
///
/// 不属于任何科目，所以存全局裸键（与 `UserProfile` 的 `birth_year` 同层），
/// 不放进按科目隔离的 `ProgressStore`——否则各科各算，还会污染云存档快照。
class DailyQuest extends ChangeNotifier {
  DailyQuest(this._prefs, {DateTime Function()? now}) : _now = now ?? DateTime.now {
    _load();
  }

  static const String _kDaily = 'daily_quest';
  static const String _kGoal = 'daily_goal';

  /// 每日目标默认 10 题（正好一局），可在设置页在 [minGoal]~[maxGoal] 之间调整。
  static const int defaultGoal = 10;
  static const int minGoal = 5;
  static const int maxGoal = 50;
  static const int goalStep = 5;

  final SharedPreferences _prefs;
  final DateTime Function() _now;

  String _date = '';
  int _done = 0;
  int _goal = defaultGoal;

  static Future<DailyQuest> load({DateTime Function()? now}) async {
    final prefs = await SharedPreferences.getInstance();
    return DailyQuest(prefs, now: now);
  }

  String get _today {
    final t = _now();
    final m = t.month.toString().padLeft(2, '0');
    final d = t.day.toString().padLeft(2, '0');
    return '${t.year}-$m-$d';
  }

  /// 当日已答题数；跨过零点自动按 0 计。
  int get done {
    _rollover();
    return _done;
  }

  int get goal => _goal;

  /// 当日是否已打卡：答满目标题数。
  bool get checkedIn => done >= _goal;

  /// 进度条比例（0~1）。超过目标时夹到 1。
  double get progress => _goal <= 0 ? 0 : (done / _goal).clamp(0.0, 1.0);

  void _load() {
    final storedGoal = _prefs.getInt(_kGoal);
    _goal = (storedGoal ?? defaultGoal).clamp(minGoal, maxGoal);
    final raw = _prefs.getString(_kDaily);
    if (raw == null) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final date = map['date'];
      final done = map['done'];
      if (date is String && done is int && done >= 0) {
        _date = date;
        _done = done;
      }
    } catch (_) {
      // 脏数据按今天 0 起算，不让一份坏 payload 毁掉打卡。
    }
    _rollover();
  }

  /// 跨日清零：日期不同就当年计数归零。
  void _rollover() {
    final today = _today;
    if (_date != today) {
      _date = today;
      _done = 0;
    }
  }

  /// 记一局答题：按本地日期累计，跨零点后从 0 重计。
  Future<void> recordAnswered(int count) async {
    if (count <= 0) return;
    _rollover();
    _done += count;
    await _prefs.setString(
      _kDaily,
      jsonEncode(<String, Object>{'date': _date, 'done': _done}),
    );
    notifyListeners();
  }

  /// 修改每日目标，夹在 [minGoal]~[maxGoal]。
  Future<void> setGoal(int value) async {
    final next = value.clamp(minGoal, maxGoal);
    if (next == _goal) return;
    _goal = next;
    await _prefs.setInt(_kGoal, next);
    notifyListeners();
  }
}
