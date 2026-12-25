# UI 细节收口整改方案（给实现 Agent 的执行 Spec）

> 起草：2026-12-25（基于 0.5.8+21 / commit `1334e8b` 静态审查）。
> 目标：**用最小可逆改动收口项目 UI 的令牌漂移、语义色误用、触控与读屏缺口，并补齐登录/云同步两个边缘页的完成度与测试。**
> 本文档自包含，可直接交给编码 Agent（如 DeepSeek）分批实施。

---

## 0. 范围与硬护栏（必读）

### 范围
- 仅改 UI 表现层、共享主题/组件、对应 Widget 测试与两处过期文档说明。
- **不改**：业务逻辑、题库数据、出题算法、存档格式（`toJson`/`applySnapshot`）、云端协议、`pubspec.yaml`、版本号（不发版）。

### 不可违反的项目不变量
1. **全科目统一朱红**：交互控件（主按钮、选中态、tab、喇叭按钮）统一用 `AppColors.seal`，**不按科目换色**。
2. **语义色严格分工**：
   - 答对 / 已掌握 / 成功：`AppColors.jade` / `AppColors.jadeSoft`
   - 答错 / 失败 / 危险操作：`AppColors.error` / `AppColors.errorSoft`（**禁止复用 `seal`**）
   - 可读金文字 / 焦点框：`AppColors.goldInk`（`AppColors.gold` 对纸底仅 2.88:1，**禁止用于文字或唯一焦点指示**）
   - 非交互装饰线（分隔线、进度轨、禁用描边）：`AppColors.line`
   - 可点击边界（选项、可点卡片、chip、字块、输入框、单选圆环）：`AppColors.lineStrong`
   - 禁用文字：`AppColors.disabledText`
   - 禁止新增裸 `Colors.white` / 裸 hex 色值（`english_art.dart` 插画除外）。
3. **触控底线**：可点击控件 ≥48dp，**禁用 `VisualDensity.compact`**。
4. **`SpeakButton` 保留 `GestureDetector`**：它会被放进不在 `Material` 祖先内的父级，`InkWell` 会静默失效。补按压态和 `Semantics` 时不要替换成裸 `InkWell`。
5. **答题页判题不位移**：`lib/pages/quiz_page.dart` 宽屏 `_wideFooterReserve = 184` 不能改；判题前后题干与选项中心位置变化必须 ≤1dp（`test/layout_test.dart` 有断言）。
6. **断点判断位置**：`AdaptiveBuilder` 必须放在 `ContentFrame` 外侧。
7. **文件格式与范围**：保持 LF 行尾、UTF-8 编码；不做无关重构/改名/整文件格式化；不引入新依赖。

### 明确不做（Out of Scope）
- 不做系统大字体（1.3x+）全局降级规则（单独排期）。
- 不做 reduced motion（`MediaQuery.disableAnimationsOf`）全局改造（单独排期）。
- 不删除 `AppColors` 中预留的科目色常量（`english_art.dart` 仍引用 `AppColors.english`）。
- 不重构首页与答题页的宽屏双栏骨架。

---

## 1. 已确定的默认值（实施时无需反复确认）

| 决策项 | 默认取值 |
| --- | --- |
| `SnackBarTheme` 配色 | `backgroundColor: AppColors.ink`，文字 `AppColors.card`，圆角 `12`，`behavior: SnackBarBehavior.floating`（暖墨浮条，脱离 M3 默认冷灰） |
| 11pt 小字底线 | 全部统一抬至 `12pt` |
| 窄屏 `_TopicChip` 高度 | 优先改为 `minHeight: 48`；若跑 `layout_test.dart` 在 `400×800` 下触发溢出，则回退 `44` 并在注释说明 |
| `login_page` / `sync_page` 测试文件 | 新建 `test/account_pages_test.dart` |
| 共享组件抽取范围 | 合并 `_PickChip` + `_GroupChip` 为 `AppChoiceChip`（放 `lib/widgets/common.dart`）；**本次不强制抽 `PageHeader`**（避免扩大无关页面 diff） |

---

## 2. 分批任务清单

按 **T1 → T2 → T3 → T4** 顺序执行。每批可独立跑测试并独立 commit；任何一批停下后 App 仍处于可用状态。

> 注：行号基于 commit `1334e8b`，改动前请用上下文精确匹配定位。

### T1 — 令牌收口与高优先级缺陷修复

建议提交：`fix(ui): 统一喇叭与语义色并补齐描边及触控语义`

| # | 文件与位置 | 现状问题 | 具体改法 |
| --- | --- | --- | --- |
| T1.1 | `lib/widgets/speech.dart` (`SpeakButton` ~L70, ~L82-L125；`EnglishPrompt` ~L200) | ① 默认色 `AppColors.english`（蓝），与拼音 `AppColors.seal` 不一致；② 词/字母题干旁窄屏 `size: 44` (<48dp)；③ 裸 `GestureDetector` 无 `Semantics`、无按压态反馈 | ① 默认色改为 `widget.color ?? AppColors.seal`；② `EnglishPrompt` 窄屏 `size: enlarged ? 52 : 48`；③ 保留 `GestureDetector`，补 `onTapDown`/`onTapUp`/`onTapCancel` 维护 `_pressed` 状态，按下时底色透明度微增（如 `0.12 → 0.24`），不改尺寸不抖动；④ 外层包 `Semantics(button: true, enabled: enabled, label: ...)`，语义标签按状态区分：`暂无音频` / `正在加载音频` / `慢速朗读`（`rate < 1.0`）/ `label` 或默认 `朗读` |
| T1.2 | `lib/pages/quiz_page.dart` (`_Feedback._narrowBody` ~L1557-L1565) | 答错态卡片底色是 `AppColors.errorSoft`，但折叠淡出渐变写成了 `AppColors.sealSoft`，底部接缝色差 | 将两处 `AppColors.sealSoft` 改为 `AppColors.errorSoft` |
| T1.3 | `lib/pages/quiz_page.dart` (`_CharTile` ~L1393) | 未作答填空字块描边是 `AppColors.line`（1.38:1），可点击边界过弱 | 默认（未判题且未选中）描边改为 `AppColors.lineStrong`；判题后非答案字退回 `AppColors.line` |
| T1.4 | 错误态与危险操作弹窗（4 处） | 仍复用 `AppColors.seal` / `AppColors.sealSoft`，与主按钮同色 | 统一改用 `AppColors.error` / `AppColors.errorSoft`：<br>- `lib/pages/login_page.dart` ~L204-L216（错误横幅底色、图标、文字）<br>- `lib/pages/settings_page.dart` ~L144（「退出登录」弹窗的「退出」按钮）<br>- `lib/pages/sync_page.dart` ~L116（「覆盖」）、~L152（「保留本地」确认按钮）<br>- `lib/pages/wrong_book_page.dart` ~L193（「清空」确认按钮） |
| T1.5 | `lib/pages/home_page.dart` 可点击边界（4 处） | 漏用 `AppColors.lineStrong` | - `_TopicChip` ~L783：未选中且未锁定态用 `AppColors.lineStrong`（锁定态保持 `AppColors.line`）<br>- `_PickChip` ~L1521：未选中态用 `AppColors.lineStrong`（T2.3 会合并进 `AppChoiceChip`）<br>- `_TierTile` ~L1591：未选中单选圆环用 `AppColors.lineStrong`<br>- `_StageCard` ~L1817：未选中单选圆环用 `AppColors.lineStrong` |
| T1.6 | 裸 `Colors.white` 清除（2 处） | `lib/pages/home_page.dart` ~L1533<br>`lib/pages/study_page.dart` ~L353 | 均替换为 `AppColors.card` |
| T1.7 | `lib/pages/home_page.dart` (`_TopicChip` ~L755-L805) | 超纲锁定子科目只变淡，无锁标识且读屏不知原因 | ① `Semantics` 增加 `label: locked ? '$label，高于当前学龄，不可选' : label`；② 锁定时在文字前显示小锁图标 `Icons.lock_outline`（13px，`AppColors.disabledText`，`Flexible` 防溢出），文字色改为 `AppColors.disabledText` |
| T1.8 | `lib/pages/home_page.dart` (`_StageCard` ~L1825) | 未解锁卡片使用 `Opacity(opacity: 0.75)` 整卡雾化 | 去掉 `Opacity`，改用卡片语义色：锁定态 `borderColor: AppColors.line`、标题色 `AppColors.disabledText`、副标题 `AppColors.inkFaint`（已有锁图标保持） |

---

### T2 — 全局主题补全、字号底线与共享 Chip

建议提交：`refactor(ui): 补齐主题默认样式、抬高11pt小字并抽取AppChoiceChip`

| # | 文件与位置 | 改法 |
| --- | --- | --- |
| T2.1 | `lib/theme/app_theme.dart` (`buildAppTheme`) | 在 `base.copyWith(...)` 中补齐以下四项：<br>1. `snackBarTheme`: `SnackBarThemeData(backgroundColor: AppColors.ink, contentTextStyle: const TextStyle(fontSize: 14, color: AppColors.card), behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)))`<br>2. `dialogTheme`: `DialogThemeData(backgroundColor: AppColors.card, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppMetric.radiusCard)), titleTextStyle: serif(18, weight: FontWeight.w600, spacing: 2), contentTextStyle: serif(14, color: AppColors.inkSoft, height: 1.5))`<br>3. `textButtonTheme`: `TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.inkSoft, minimumSize: const Size(48, 48)))`<br>4. `inputDecorationTheme`: `InputDecorationTheme(filled: true, fillColor: AppColors.card, contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.lineStrong)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.lineStrong)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.goldInk, width: 1.6)), disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.line)))` |
| T2.2 | 15 处 `fontSize: 11` → `12` | 逐处抬至 `12`（不要动其他字号）：<br>- `lib/pages/home_page.dart`：L1292, L1302, L1389, L1446, L1581, L1628, L1684, L1864（共 8 处）<br>- `lib/pages/quiz_page.dart`：L1578（展开全文）<br>- `lib/pages/settings_page.dart`：L211, L252, L526, L837（共 4 处）<br>- `lib/pages/sudoku_page.dart`：L654<br>- `lib/widgets/speech.dart`：L119 |
| T2.3 | `lib/widgets/common.dart` + `home_page.dart` + `study_page.dart` | 在 `common.dart` 新增 `AppChoiceChip`（`label`, `selected`, `onTap`）：`minHeight: 48`、`borderRadius: 24`、选中底 `AppColors.seal` 边 `AppColors.seal` 字 `AppColors.card`、未选中底 `AppColors.card` 边 `AppColors.lineStrong` 字 `AppColors.inkSoft`、带 `Semantics(button: true, selected: selected)`。替换 `home_page.dart` 的 `_PickChip` 和 `study_page.dart` 的 `_GroupChip` 并删除这两个私有类。 |
| T2.4 | `lib/pages/home_page.dart` (`_TopicChip` ~L774) | 尝试将 `minHeight: compact ? 44 : 48` 改为 `48`；跑 `flutter test test/layout_test.dart`。若 `400×800` 出现溢出或首页滚动回归，回退到 `44` 并在注释中注明实测原因。 |

> **注意**：`inputDecorationTheme` 生效后，检查 `study_page.dart`、`quiz_page.dart` 的 `TextField`（它们原本写了同名圆角/描边），若无需差异保持现状即可，不会冲突。

---

### T3 — 边缘页补齐（`login_page` / `sync_page`）与组件测试

建议提交：`fix(ui): 完善登录与云同步页交互状态并补齐组件测试`

| # | 文件 | 具体改法 |
| --- | --- | --- |
| T3.1 | `lib/pages/login_page.dart` | 1. 移除未使用的 `AdaptiveBuilder` 或按 `size` 保持宽屏限宽（建议：`ContentFrame(maxWidth: 480, ...)` 包住表单，并用 `Column` + `Expanded(SingleChildScrollView)` 让返回键与标题始终**贴顶**，避免平板上整页飘中）。<br>2. `PrimaryButton` 传入 `loading: _submitting`。<br>3. 密码输入框增加 `_obscurePassword` 状态（默认 `true`），`suffixIcon` 放 `IconButton`（`Icons.visibility_outlined` / `Icons.visibility_off_outlined`，`tooltip: '显示密码' / '隐藏密码'`，`color: AppColors.inkSoft`）。<br>4. 两个 `TextFormField` 去掉裸 `border: OutlineInputBorder()`，直接继承 T2.1 的 `inputDecorationTheme`。<br>5. 若切换登录/注册模式，清空 `_error` 并 `reset()` 表单（已有，保持）。 |
| T3.2 | `lib/pages/sync_page.dart` | 1. 将 `AdaptiveBuilder` 改为顶对齐布局（确认 `Column` 撑满高度，标题贴顶，不要被 `ContentFrame` 的 `Center` 拉到中间）。`ContentFrame(maxWidth: 720, ...)`。<br>2. 给 `_message` 配状态枚举 `enum _SyncStatus { info, success, error }`：成功用 `AppColors.jade` / `AppColors.jadeSoft` 描边 `jade.withValues(alpha: 0.45)`；失败（网络异常、`AccountException`）用 `AppColors.error` / `AppColors.errorSoft`；无存档等中性提示用 `AppColors.inkSoft` / `AppColors.card`。<br>3. 当 `_busyTopic == topic.id` 时，右侧操作区显示 `20×20` 的 `CircularProgressIndicator(strokeWidth: 2, color: AppColors.seal)`（替代两个灰掉的图标按钮，或放在图标前占住等宽）。<br>4. 顶部账号副标题与按钮文案保持不变。 |
| T3.3 | 新建 `test/account_pages_test.dart` | 参考 `test/account_service_test.dart` 的假 `ApiTransport` 写法（**不要 mock `dart:io HttpClient`**），覆盖：<br>- `LoginPage`：在 `400×800` 与 `1280×800` 渲染无溢出；空表单校验报错；密码显隐按钮切换 `obscureText`；模拟登录失败时错误横幅使用 `AppColors.error` / `AppColors.errorSoft`；登录中 `PrimaryButton` 渲染 `CircularProgressIndicator`。<br>- `SyncPage`：在 `400×800` 与 `1280×800` 渲染无溢出；列表展示科目名与局数；点击上传中显示进度圈、完成后显示成功消息卡（`AppColors.jadeSoft`）；服务端报错时显示错误卡（`AppColors.errorSoft`）。 |

---

### T4 — 文档同步（最小改动）

建议提交：`docs: 同步首页右上角入口与 UI 整改状态`

- `AGENTS.md`：修正「首页右上角是书本图标 `Icons.auto_stories_outlined`，不再有印章文案」一句 → 说明学科页右上角是「玩数独」chip + 设置齿轮图标；书本图标用于数独首页的「去学习」chip。
- `docs/ui-redesign-plan.md`：顶部加一行提示指向 `docs/ui-polish-plan.md`（不重写历史记录）。

---

## 3. 验证与完成判据

### 机械验证（全部必须执行）
```powershell
flutter analyze
flutter test
```

### 静态复核（验证令牌零回退）
```powershell
python -c "
import re, pathlib
pages = list(pathlib.Path('lib/pages').glob('*.dart')) + list(pathlib.Path('lib/widgets').glob('*.dart'))
checks = {
    'Colors.white': (pages, r'(?<![A-Za-z])Colors\.white\b'),
    'fontSize_11': (pages, r'fontSize:\s*11\b'),
    'speech_english_color': ([pathlib.Path('lib/widgets/speech.dart')], r'AppColors\.english\b'),
    'quiz_sealSoft_gradient': ([pathlib.Path('lib/pages/quiz_page.dart')], r'AppColors\.sealSoft'),
}
for name, (files, pat) in checks.items():
    hits = []
    for f in files:
        for i, line in enumerate(f.read_text(encoding='utf-8').splitlines(), 1):
            if re.search(pat, line):
                hits.append(f'{f.as_posix()}:{i}: {line.strip()}')
    print(f'{name}: {len(hits)} hits')
    for h in hits: print('  ', h)
"
```

期望结果：
- `Colors.white`: **0 hits**
- `fontSize_11`: **0 hits**
- `speech_english_color`: **0 hits**
- `quiz_sealSoft_gradient`: **仅剩** `_Slot` 已填字槽底色（若存在），`_Feedback._narrowBody` 淡出渐变处为 **0 hits**。

### 完成判据 checklist
- [ ] `flutter analyze` 0 error / 0 warning / 0 info
- [ ] `flutter test` 全部用例通过（含新增 `test/account_pages_test.dart`、`test/layout_test.dart`、`test/secondary_ui_test.dart`、`test/sudoku_test.dart`）
- [ ] 静态复核 4 项符合期望
- [ ] 答题页宽屏判题前后题干位移断言保持通过（≤1dp）
- [ ] `login_page` 与 `sync_page` 确认 `400×800` / `1280×800` 均顶对齐且无溢出
- [ ] 收尾汇报时注明：**改了什么、验证了什么、未验证项**（例如：若未打 release APK、未做真机衬线/文楷截图与 TalkBack 手势复验，如实写明）
