import 'package:flutter_test/flutter_test.dart';
import 'package:poem_quiz/data/daily_quest.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<DailyQuest> loadAt(DateTime Function() now) async {
    final prefs = await SharedPreferences.getInstance();
    return DailyQuest(prefs, now: now);
  }

  test('默认目标 10 题，未答题时未打卡', () async {
    final quest = await loadAt(() => DateTime(2026, 12, 24, 9));
    expect(quest.goal, DailyQuest.defaultGoal);
    expect(quest.done, 0);
    expect(quest.checkedIn, isFalse);
    expect(quest.progress, 0);
  });

  test('同日累计，答满目标即打卡', () async {
    final quest = await loadAt(() => DateTime(2026, 12, 24, 9));
    await quest.recordAnswered(4);
    expect(quest.done, 4);
    expect(quest.checkedIn, isFalse);
    expect(quest.progress, closeTo(0.4, 0.001));

    await quest.recordAnswered(6);
    expect(quest.done, 10);
    expect(quest.checkedIn, isTrue);
    expect(quest.progress, 1);

    // 超额继续答不封顶，进度条夹到 1。
    await quest.recordAnswered(5);
    expect(quest.done, 15);
    expect(quest.progress, 1);
  });

  test('跨日自动清零，目标保留', () async {
    var now = DateTime(2026, 12, 24, 23, 50);
    final prefs = await SharedPreferences.getInstance();
    final quest = DailyQuest(prefs, now: () => now);
    await quest.setGoal(20);
    await quest.recordAnswered(10);
    expect(quest.done, 10);

    now = DateTime(2026, 12, 25, 0, 10);
    expect(quest.done, 0, reason: '跨零点后当日计数应从 0 起算');
    expect(quest.checkedIn, isFalse);
    expect(quest.goal, 20, reason: '目标不应随跨日重置');

    await quest.recordAnswered(10);
    expect(quest.done, 10, reason: '跨日首局应只算今天的量');
    expect(quest.checkedIn, isFalse);

    // 重新加载：昨天的数据不应带进今天。
    final reloaded = DailyQuest(prefs, now: () => now);
    expect(reloaded.done, 10);
    expect(reloaded.goal, 20);
  });

  test('落盘后可读回当天进度与目标', () async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime(2026, 12, 24, 9);
    final quest = DailyQuest(prefs, now: () => now);
    await quest.setGoal(15);
    await quest.recordAnswered(7);

    final reloaded = DailyQuest(prefs, now: () => now);
    expect(reloaded.goal, 15);
    expect(reloaded.done, 7);
    expect(reloaded.checkedIn, isFalse);
  });

  test('目标夹在 5~50 之间', () async {
    final quest = await loadAt(() => DateTime(2026, 12, 24));
    await quest.setGoal(1);
    expect(quest.goal, DailyQuest.minGoal);
    await quest.setGoal(999);
    expect(quest.goal, DailyQuest.maxGoal);
    await quest.setGoal(25);
    expect(quest.goal, 25);
  });

  test('goal 改动会通知监听者', () async {
    final quest = await loadAt(() => DateTime(2026, 12, 24));
    var notified = 0;
    quest.addListener(() => notified++);
    await quest.recordAnswered(3);
    await quest.setGoal(20);
    expect(notified, 2);
  });

  test('非正数不计入；脏数据回落默认值', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'daily_quest': 'not-json',
      'daily_goal': 3,
    });
    final prefs = await SharedPreferences.getInstance();
    final quest = DailyQuest(prefs, now: () => DateTime(2026, 12, 24));
    expect(quest.done, 0);
    expect(quest.goal, DailyQuest.minGoal, reason: '越界目标夹回下限');

    await quest.recordAnswered(0);
    await quest.recordAnswered(-5);
    expect(quest.done, 0);
  });
}
