# 英语科目缺口补齐（basic-english 并入）Spec

> 状态：已发布（0.5.7+20，2026-12-24；T1–T6 完成、门禁三条通过；新增音频待生成上传）
> 前置：英语跟读（`docs/specs/2026-12-24-english-read-aloud.md`）先收口（WIP = 1）
> 来源：开源项目 [JohnBendfeldt/basic-english](https://github.com/JohnBendfeldt/basic-english)（MIT，品牌名/域名/标识不可复用）
> 待办表入口：`docs/development-progress.md`「功能待办表」

## Problem Statement

英语启蒙此前依赖远程菲教，外教侧不稳定已停课。「拾」的英语科目已有字母、单词、句子与四种题型，但对照 basic-english 有明显缺口：没有拼读、没有数字与时间、没有常用短语、听写只能靠字块拼写而不能打字、掌握度只有「答对过」二元且不做分级推进、没有慢速播放与打字提示。直接二开 basic-english 为独立 Flutter App 会重复造一遍题库/音频懒下载/账号云同步/离线/插画/UI 体系，且把孩子的使用分散到两个 App。

## Solution

不另起 App，把 basic-english 的缺口能力并入「拾」的英语科目：

1. 新增内容：常用短语（约 30 条）与数字、时间（约 34 条），中文释义，按学龄分档；
2. 新增科目「拼读」：英语组下的独立子科目，按音素阶段分层（Phase 2→5）；
3. 新增题型：听音打字（含容错判定与首字母提示）、数字/时间互转、拼读两型；
4. 3 级掌握度（0~3）与出题优先级联动；
5. 英语音频 0.7x 慢速播放。

## User Stories

1. As a 孩子, I want 用键盘听音打词/打句, so that 比字块拼写更接近真实拼写练习
2. As a 孩子, I want 打错一两个字母仍可判对（有容错）, so that 不会被小笔误打击
3. As a 孩子, I want 打字题有首字母和下划线提示, so that 不会完全无从下手
4. As a 孩子, I want 数字与时间既能看数字写英文、也能听英文写数字, so that 学到能说会写的实用英文
5. As a 孩子, I want 学到常用短语（问候、礼貌、求助、出行）, so that 能开口用简单的英语
6. As a 孩子, I want 在「拼读」里按音素阶段练读音与拼读合成, so that 见词能读、听音能写
7. As a 孩子, I want 没听清时可以 0.7x 慢速再听一遍, so that 能分辨细节音
8. As a 孩子, I want 同一内容答对多次后不再反复出现, so that 能感觉到自己掌握了
9. As a 家长, I want 掌握度细分为 0~3 级且有序列推进, so that 学习进度比「答对过」更真实
10. As a 家长, I want 短语/数字条目的中文释义, so that 孩子看得懂、我能检查
11. As a 维护者, I want 复用现有题库脚本、音频管线与存档框, so that 不新增一套基础设施
12. As a 维护者, I want 新题型遵守 QuestionKind 穷尽、题库唯一性与序列化往返约束, so that 交付门禁不破

## Implementation Decisions

### 形态与边界

- **并入「拾」的英语科目**，不做独立 Flutter App；不改动现有 `Topic.id`（`english`）——它是存档前缀。
- 不使用 basic-english 的 Supabase / OAuth 云同步（「拾」已有 shi-api 账号云同步）、不复用其品牌命名。
- 释义一律**中文**（按中文重写，不照搬其英文 ESL 释义原文）；音频不用其 edge-tts mp3，走自有 Qwen 风悦 + OSS 懒下载管线。
- 不做对话挖空（basic-english 的 `CONVERSATIONAL_DIALOGUES` 需重写，本轮不搬）。

### 内容

- **常用短语约 30 条**与**数字/时间约 34 条**：新增到英语题库（由 `tool/` 脚本从 JSON 生成，不手改 dart），中文释义，学龄 1~3 分档（数字 1-20/整十 → 一~二年级，100/1000 与时间表达 → 三年级；未定默认）。
- **拼读**：`group: 'english'` 下的新科目「拼读」（`tabLabel: '拼读'`，英语组因此出现二级 tab），按 *Letters and Sounds* 阶段分层并映射年级（Phase 2→1、Phase 3→2、Phase 4→3、Phase 5→3/拓展，未定默认）；条目与音频同样由 `tool/` 脚本生成。
- 现有英语题型的守门要排除非单词条目（数字/时间/短语），避免「听 cat 选 H」式错位；句子音频键按下标命名，**新句子只能追加到末尾**。

### 题型

- 新增 `englishDictation`（听音打词/句与时间短语，键盘输入）；提示给首字母 + 下划线，判题后显示正确答案（与选择题一致，只判一次）。
- 新增 `englishNumber`（数字 ↔ 英文互转，四选一；题干带位数或词数提示；纯时间短语另可走听写）。
- 新增 `phonicsSound`（听音素选字母组合）与 `phonicsBlend`（拼读合成，如 c-a-t → cat；例词与字母组合相同的条目不参与）。
- `QuestionKind` 新成员必须在 `QuizEngine._tryMake` 的 switch 中穷尽，否则整套测试编译失败。

### 容错判定（纯函数）

- 归一步：去括号、转小写、去标点、合并空白；目标答案支持 `/` 多答案与括号变体。
- 匹配成功任一：归一精确匹配、数字等价（0-20/整十/100/1000）、同义词/缩写/冠词（a/an/the）容忍、子串包含（**仅句子/短语**、长短比 ≥ 0.6；单词不走子串，避免 `at` 判对 `cat`）、Levenshtein 容错（目标长度 ≥ 5 时至少容忍 1 个编辑，更长按 `floor((len-1)/5)` 放宽：5~10 字 1 个、11 字起 2 个；数字不同的句子不放行）。
- 只用于打字类题型；选择题的干扰项逻辑不变。

### 掌握度（0~3 级）

- `ProgressStore` 新增 `masteryLevels`（entryId → 0..3）；英语答对 +1（上限 3）、答错 -1（下限 0）。
- 3 级为「已掌握」：英语出题把它排到最后，只有没有未掌握条目可出时才出（避免空局）；不写死排除。
- 必须同步 `toJson()` / `applySnapshot()`、递增 `snapshotVersion`，并补序列化往返用例（存档格式边界）。

### 慢速与提示

- `SpeechAudio` 支持 0.7x 播放速度；英语听音题干与学习/错题本的喇叭旁加「慢速」按钮；音频失败不挡作答。
- 拼写/听写提示：首字母 + 下划线；数字题提示位数或词数。

### 任务分解（薄层切片，每阶段独立可验）

- **T1 内容**：短语/数字时间题库脚本与生成结果、中文释义、年级分档、`test/english_test.dart` 完整性用例。
- **T2 拼读科目**：拼读条目、`Topic` 注册、`phonicsSound` / `phonicsBlend` 引擎与用例。
- **T3 题型**：`englishDictation`（+ 容错纯函数）与 `englishNumber`，守门排除非单词条目，switch 穷尽。
- **T4 存储**：`masteryLevels` + 出题优先级 + 序列化往返与 `snapshotVersion` 递增。
- **T5 音频/UI**：慢速播放、提示展示、键盘输入组件、三档宽度布局与回归。
- **T6 串联网关**：`flutter test` 全绿 + `flutter analyze` 无问题 + 音频校验脚本通过。

## Testing Decisions

- 好测试只测外部行为：判定结果、出题守卫、序列化往返、页面状态；不测私有实现。
- 容错纯函数单测：精确/数字等价/同义词/冠词/子串比/Levenshtein 边界（长度 2/3/5/10）与空输入。
- 引擎单测（先例 `test/quiz_engine_test.dart`）：新题型可生成、干扰项无双答案、数字/短语不进单词题、拼读题池容量。
- 题库完整性（先例 `test/english_test.dart`）：id 唯一、每档有题、中文释义非空、音频键一一对应。
- 存储（先例 `test/progress_store_test.dart`）：掌握度升降与夹取、出题优先级、序列化往返、`snapshotVersion`。
- UI（先例 `test/layout_test.dart`）：打字题输入/提示/容错判对反馈、慢速按钮；拼读科目首页二级 tab 出现；三档宽度无溢出。
- 音频校验：新增条目音频走 `tool/gen_english.py --audio` + `tool/verify_english_audio.py` 全量 ASR 校验后才上传 OSS。
- **待确认 seam**：`SpeechAudio` 直接持有 `AudioPlayer`，慢速播放的测试注入点尚无先例——需抽窄接口或记录调用参数，实施前确认。

## Out of Scope

- 独立 Flutter App（已否决）
- Supabase / OAuth / 其云同步与统计页
- basic-english 的英文 ESL 释义原文
- 对话挖空（`CONVERSATIONAL_DIALOGUES`）
- 答错「I was right」改判按钮
- 跟读（口语评测，已有独立 spec 并先行）

## Further Notes

- **顺序**：跟读先实现收口，本功能随后；两项都动英语科目，严格 WIP = 1。
- 本 spec 替代待办表中「英语拼读（phonics）待规划」一行，拼读并入本功能。
- 版权：basic-english 代码 MIT；品牌名、域名、标识保留给官方平台，不得复用；内容按中文释义重写，音频走自有管线。
- 需用户拍板（实施前）：① 拼读阶段与年级映射；② 短语与数字条目的最终条数与分档；③ 慢速是否只做英语；④ 容错规则是否也用于现有 `englishSpell`（当前默认不动，只用于新打字题型）。
