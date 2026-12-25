import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poem_quiz/data/account_service.dart';
import 'package:poem_quiz/data/profile.dart';
import 'package:poem_quiz/data/progress_store.dart';
import 'package:poem_quiz/data/topic.dart';
import 'package:poem_quiz/data/topics.dart';
import 'package:poem_quiz/pages/login_page.dart';
import 'package:poem_quiz/pages/sync_page.dart';
import 'package:poem_quiz/theme/app_theme.dart';
import 'package:poem_quiz/widgets/adaptive.dart';
import 'package:poem_quiz/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 假传输层：支持预设响应与可控挂起，便于断言请求中 loading 状态。
class _FakeTransport implements ApiTransport {
  _FakeTransport([List<ApiResponse>? responses])
      : responses = responses ?? <ApiResponse>[];

  final List<ApiResponse> responses;
  int _index = 0;

  /// 非空时挂起返回（Completer 完成后返回其值）。
  Future<ApiResponse> Function()? onSendAsync;

  @override
  Future<ApiResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) async {
    if (onSendAsync != null) return onSendAsync!();
    return responses[_index++];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  const phone = Size(400, 800);
  const tabletLandscape = Size(1280, 800);

  Future<void> pumpAt(
    WidgetTester tester,
    Size size,
    Widget child,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: child));
    await tester.pumpAndSettle();
  }

  group('LoginPage', () {
    for (final (name, size) in <(String, Size)>[
      ('窄屏 400×800', phone),
      ('宽屏 1280×800', tabletLandscape),
    ]) {
      testWidgets('$name 顶对齐渲染无溢出', (tester) async {
        final account = AccountService(transport: _FakeTransport());
        await pumpAt(tester, size, LoginPage(account: account));

        final backTop = tester.getTopLeft(find.byTooltip('返回')).dy;
        expect(backTop, lessThan(80), reason: '$name 返回键与标题应贴顶');
        expect(tester.getSize(find.byType(ContentFrame).first).height,
            greaterThanOrEqualTo(size.height - 24));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('空表单校验报错', (tester) async {
      final account = AccountService(transport: _FakeTransport());
      await pumpAt(tester, phone, LoginPage(account: account));

      await tester.tap(find.widgetWithText(PrimaryButton, '登录'));
      await tester.pumpAndSettle();

      expect(find.text('请输入用户名'), findsOneWidget);
      expect(find.text('请输入密码'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('密码显隐按钮切换 obscureText', (tester) async {
      final account = AccountService(transport: _FakeTransport());
      await pumpAt(tester, phone, LoginPage(account: account));

      TextField passwordField() => tester.widget<TextField>(
            find
                .ancestor(
                  of: find.text('密码'),
                  matching: find.byType(TextField),
                )
                .first,
          );

      expect(passwordField().obscureText, isTrue);
      await tester.tap(find.byTooltip('显示密码'));
      await tester.pumpAndSettle();
      expect(passwordField().obscureText, isFalse);
      expect(find.byTooltip('隐藏密码'), findsOneWidget);

      await tester.tap(find.byTooltip('隐藏密码'));
      await tester.pumpAndSettle();
      expect(passwordField().obscureText, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('模拟登录失败时错误横幅使用 error 与 errorSoft', (tester) async {
      final account = AccountService(
        transport: _FakeTransport(<ApiResponse>[
          ApiResponse(
            400,
            jsonEncode(<String, String>{'error': '用户名或密码不正确'}),
          ),
        ]),
      );
      await pumpAt(tester, phone, LoginPage(account: account));

      await tester.enterText(
        find.widgetWithText(TextFormField, '用户名'),
        'kiduser',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, '密码'),
        'password123',
      );
      await tester.tap(find.widgetWithText(PrimaryButton, '登录'));
      await tester.pumpAndSettle();

      expect(find.text('用户名或密码不正确'), findsOneWidget);
      final card = find.ancestor(
        of: find.text('用户名或密码不正确'),
        matching: find.byType(InkCard),
      );
      final container = tester.widget<Container>(
        find.descendant(of: card, matching: find.byType(Container)).first,
      );
      final decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, AppColors.errorSoft);

      final text = tester.widget<Text>(
        find.descendant(of: card, matching: find.byType(Text)),
      );
      expect(text.style!.color, AppColors.error);
      expect(tester.takeException(), isNull);
    });

    testWidgets('登录中 PrimaryButton 渲染 CircularProgressIndicator', (tester) async {
      final transport = _FakeTransport();
      final account = AccountService(transport: transport);
      await pumpAt(tester, phone, LoginPage(account: account));

      await tester.enterText(
        find.widgetWithText(TextFormField, '用户名'),
        'kiduser',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, '密码'),
        'password123',
      );

      var respond = false;
      transport.onSendAsync = () async {
        while (!respond) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        return ApiResponse(
          200,
          jsonEncode(<String, dynamic>{'token': 'tok', 'expiresIn': 3600}),
        );
      };

      await tester.tap(find.widgetWithText(PrimaryButton, '登录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));

      final primary = tester.widget<PrimaryButton>(find.byType(PrimaryButton));
      expect(primary.loading, isTrue);
      expect(
        find.descendant(
          of: find.byType(PrimaryButton),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      respond = true;
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsNothing, reason: '登录成功应返回上一页');
      expect(tester.takeException(), isNull);
    });
  });

  group('SyncPage', () {
    Future<
        ({
          AccountService account,
          Map<String, ProgressStore> stores,
          UserProfile profile,
        })> makeDeps(_FakeTransport transport) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'account_token': 'tok',
        'account_username': 'kid',
        'account_expires_at':
            DateTime.now().millisecondsSinceEpoch + 3600000,
      });
      final account = AccountService(transport: transport);
      await account.load();
      final stores = <String, ProgressStore>{
        for (final t in kTopics) t.id: await ProgressStore.load(topicId: t.id),
      };
      await stores[kPoetryTopic.id]!.recordSession(
        score: 8,
        answered: 10,
        correct: 8,
        wrongIds: const <String>[],
        clearedIds: const <String>[],
      );
      final profile = await UserProfile.load();
      return (account: account, stores: stores, profile: profile);
    }

    Widget buildSync(
      ({
        AccountService account,
        Map<String, ProgressStore> stores,
        UserProfile profile,
      }) deps,
      List<Topic> topics,
    ) =>
        SyncPage(
          account: deps.account,
          stores: deps.stores,
          topics: topics,
          profile: deps.profile,
        );

    for (final (name, size) in <(String, Size)>[
      ('窄屏 400×800', phone),
      ('宽屏 1280×800', tabletLandscape),
    ]) {
      testWidgets('$name 顶对齐渲染无溢出并展示科目名与局数', (tester) async {
        final deps = await makeDeps(_FakeTransport());
        await pumpAt(
          tester,
          size,
          buildSync(deps, <Topic>[kPoetryTopic, kPinyinTopic]),
        );

        expect(tester.getTopLeft(find.byTooltip('返回')).dy, lessThan(80));
        expect(find.text(kPoetryTopic.name), findsOneWidget);
        expect(find.text(kPinyinTopic.name), findsOneWidget);
        expect(find.text('1 局 · 答对 8/10'), findsOneWidget);
        expect(find.text('0 局 · 答对 0/0'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('点击上传中显示进度圈、完成后显示成功消息卡', (tester) async {
      final transport = _FakeTransport(<ApiResponse>[
        ApiResponse(
          200,
          jsonEncode(<String, dynamic>{
            'topicId': 'poetry',
            'version': 1,
            'updatedAt': 1,
            'payload': '{}',
          }),
        ),
      ]);
      final deps = await makeDeps(transport);
      await pumpAt(
        tester,
        phone,
        buildSync(deps, <Topic>[kPoetryTopic, kPinyinTopic]),
      );

      var respond = false;
      transport.onSendAsync = () async {
        while (!respond) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        return ApiResponse(
          200,
          jsonEncode(<String, dynamic>{
            'topicId': 'poetry',
            'version': 1,
            'updatedAt': 1,
            'payload': '{}',
          }),
        );
      };

      await tester.tap(find.byTooltip('上传到云端').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(CircularProgressIndicator),
          matching: find.byType(InkCard),
        ),
        findsOneWidget,
      );
      final busyCard = find.ancestor(
        of: find.byType(CircularProgressIndicator),
        matching: find.byType(InkCard),
      );
      expect(
        find.descendant(of: busyCard, matching: find.byType(IconButton)),
        findsNothing,
      );
      expect(find.byTooltip('上传到云端'), findsOneWidget,
          reason: '未在同步的另一行仍保留操作按钮');

      respond = true;
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('「${kPoetryTopic.name}」已上传（云端版本 1）'), findsOneWidget);
      final card = find.ancestor(
        of: find.text('「${kPoetryTopic.name}」已上传（云端版本 1）'),
        matching: find.byType(InkCard),
      );
      final container = tester.widget<Container>(
        find.descendant(of: card, matching: find.byType(Container)).first,
      );
      final decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, AppColors.jadeSoft);
      expect(tester.takeException(), isNull);
    });

    testWidgets('服务端报错时显示错误卡', (tester) async {
      final deps = await makeDeps(_FakeTransport(<ApiResponse>[
        ApiResponse(
          500,
          jsonEncode(<String, String>{'error': '服务器开小差了'}),
        ),
      ]));
      await pumpAt(
        tester,
        phone,
        buildSync(deps, <Topic>[kPoetryTopic]),
      );

      await tester.tap(find.byTooltip('上传到云端'));
      await tester.pumpAndSettle();

      expect(find.text('服务器开小差了'), findsOneWidget);
      final card = find.ancestor(
        of: find.text('服务器开小差了'),
        matching: find.byType(InkCard),
      );
      final container = tester.widget<Container>(
        find.descendant(of: card, matching: find.byType(Container)).first,
      );
      final decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, AppColors.errorSoft);
      expect(tester.takeException(), isNull);
    });
  });
}
