# NihonList：SwiftUI (iOS) → Jetpack Compose (Android) 迁移说明

> 适用版本：Android `1.1.0`（versionCode 2），minSdk 31（Android 12），compileSdk 36，Kotlin 2.3.x，Jetpack Compose（Material 3）。
> iOS 源码目录 `Sources/` 保持只读参考，Android 工程位于 `android/`，二者组成 monorepo。

## 1. 技术栈与约束

| 约束 | 实现 |
| --- | --- |
| 语言 / UI | Kotlin + Jetpack Compose（Material 3），无任何跨平台 UI 框架 |
| 状态管理 | `AppViewModel`（AndroidViewModel）+ `StateFlow`；跨配置变更的瞬时状态用 `rememberSaveable`，持久偏好用 DataStore，结构化数据用 Room |
| 本地持久化 | Room（词状态、语法状态、计划、打卡、测验桶、错题/收藏本、笔记、AI 缓存、句子解析、真题记录）；DataStore（`AppSettings`）；文件名/JSON 文件用于试卷、会话、笔迹、音频缓存 |
| 导航 | Navigation Compose（`ui/nav/AppNav.kt`，底部 5 个 Tab + 全部二级路由） |
| 液态玻璃 | `com.qmdeve.liquidglass:core:1.0.3`（AndroidLiquidGlassView，真实折射 + 色散；API 33+ 生效，API 31–32 退化为半透明渐变 + 高光描边）。Mochi 仅保留主题壳，不再承担玻璃渲染。采样源为 `MainActivity` 中的内容 `ComposeView`，玻璃 View 统一挂在同级 overlay 层（`ui/components/LiquidGlass.kt`） |

## 2. 核心映射规则（SwiftUI → Compose）

| SwiftUI | Compose |
| --- | --- |
| `VStack` / `HStack` / `ZStack` | `Column` / `Row` / `Box` |
| `List` / `ForEach` / `ScrollView+LazyVStack` | `LazyColumn`（`items`/`itemsIndexed`） |
| `GeometryReader` | `BoxWithConstraints` / `Canvas` 尺寸 |
| `@State` | `remember { mutableStateOf() }` / `rememberSaveable` |
| `@Observable` / `ObservableObject`（AppStore、各 Cache） | `AppViewModel` + `StateFlow` / 单例缓存类 + `StateFlow` |
| `.task` / `Task {}` | `LaunchedEffect` / `rememberCoroutineScope().launch` |
| `Form` + `Section` | `LazyColumn` + `SectionCard` / `SectionTitle` |
| `.sheet` / `.fullScreenCover` | 路由页面或 `Dialog`；平板宽屏统一走全屏路由（对应 iOS `AdaptivePresentation` 的 regular 全屏策略） |
| `DatePicker` / `TimePicker` | 系统 `TimePickerDialog`（提醒时间） |
| `.fileExporter` / `.fileImporter` | Storage Access Framework（`CreateDocument` / `OpenDocument`） |
| `AVAudioPlayer` + `AVSpeechSynthesizer` + `MPNowPlayingInfoCenter` | Media3 ExoPlayer + `MediaSessionService`（`PlaybackService`）+ Android `TextToSpeech(ja-JP)` |
| `UNUserNotificationCenter`（每日提醒 + 角标） | `AlarmManager` + `NotificationManager`（渠道 `daily_reminder`、`app_badge`） |

## 3. SwiftUI 文件 → Compose 文件对照

| iOS（`Sources/NihonList/`） | Android（`android/app/src/main/java/com/nihonlist/app/`） |
| --- | --- |
| `Views/MainStudyView.swift`、`Views/StudyView.swift` | `ui/screens/StudyScreen.kt`（`WordsScreen`） |
| `Views/GrammarView.swift`、`Views/GrammarDetailView.swift`、`Views/GrammarPlanView.swift` | `ui/screens/GrammarScreens.kt` |
| `Views/QuizView.swift`、`DictationView.swift`、`SpellingView.swift` | `ui/screens/PracticeScreens.kt` |
| `Views/ExamStudyView.swift`、`ExamOverviewView.swift`、`ExamDetailView.swift`、`ExamClipPlayerView.swift`、`ExamRecordsView.swift` | `ui/screens/ExamScreens.kt`、`ui/screens/ExamDetailScreen.kt` |
| `Views/StudyView.swift`（词单/生词本/错题本）、`WordbookView.swift`、`WrongBookView.swift`、`KnownListView.swift`、`StudySearchView.swift` | `ui/screens/WordScreens.kt` |
| `Views/UIParts.swift`、`Components` 等通用组件 | `ui/components/Components.kt`、`ui/components/MarkdownText.kt` |
| `Views/SettingsView.swift` | `ui/screens/SettingsScreens.kt`（`SettingsScreen`） |
| `Views/WordSettingsView.swift`、`GrammarSettingsView.swift`、`Settings` 练习设置 | `ui/screens/SettingsScreens.kt` |
| `Views/PronunciationSettingsView.swift` | `ui/screens/SettingsScreens.kt`（`PronunciationSettingsScreen`） |
| `Views/AISettingsView.swift` | `ui/screens/SettingsScreens.kt`（`AISettingsScreen`） |
| `Views/DictionarySettingsView.swift` | `ui/screens/SettingsScreens.kt`（`DictionarySettingsScreen`） |
| `Views/DataSettingsView.swift` | `ui/screens/DataSettingsScreen.kt` |
| `Views/LearningDataSettingsView.swift` | `ui/screens/LearningDataScreen.kt` |
| `Views/StorageSettingsView.swift` | `ui/screens/StorageScreen.kt` |
| `Views/AboutView.swift` | `ui/screens/SettingsScreens.kt`（`AboutScreen`） |
| `Views/KanaTableView.swift`、`KanaStrokeView.swift` | `ui/screens/KanaScreen.kt`（五十音表 + 笔顺卡片 + KanjiVG 路径解析） |
| `Views/SentenceAnalysisView.swift` | `ui/screens/SentenceAnalysisScreen.kt` |
| `Views/NoteEditorView.swift`、`HandwritingCanvasView.swift`、`HandwritingOCRService.swift`、`NotePaper/NoteExport/NoteReferenceCards` | `ui/screens/NoteScreens.kt`（笔记本列表 + 编辑器 + 手写画布 + ML Kit 手写识别） |
| `Views/PlanCenterView.swift`、`PlanSetupViews.swift`、`PlanSheet.swift`、`GrammarPlanSheet.swift` | `ui/screens/PlanScreens.kt` |
| `Views/StatsView.swift` | `ui/screens/StatsScreen.kt` |
| `Views/SetupView.swift` | `ui/screens/SetupScreen.kt` |
| `Views/HomeView.swift` | `ui/screens/HomeScreen.kt` |
| `Views/AdaptivePresentation.swift` | `ui/nav/AppNav.kt`（宽屏左侧导航栏）+ 全屏路由 |
| `Models/Models.swift`、`AppStore.swift`、`GrammarModels.swift`、`VocabStore.swift`、`PlanSource.swift`、`SpellingForm.swift`、`BookSort.swift`、`UserSettingsDefaults.swift` | `AppStore.kt`、`data/Models.kt`、`data/ContentRepository.kt`、`data/prefs/SettingsStore.kt`、`data/db/AppDatabase.kt` |
| `Models/ExamModels.swift`、`ExamDetailPresenter.swift` | `data/ExamModels.kt`、`ui/screens/ExamDetailScreen.kt` |
| `Services/ResourceHost.swift` | `util/ResourceHost.kt` |
| `Services/ExamPaperLoader.swift`、`ExamPaperCache.swift`、`ExamClipStore.swift`、`ExamAudioCache.swift`、`ExamClipCache.swift`、`ExamPictureStore.swift` | `data/ExamPaperLoader.kt`、`data/ExamModels.kt` |
| `Services/SpeechService.swift`、`AudioCache.swift`、`ExampleAudioCache.swift`、`GrammarSpeech.swift` | `util/SpeechController.kt`、`util/AudioCaches.kt`、`util/GrammarSpeech.kt` |
| `Services/NowPlayingCenter.swift` | `util/NowPlaying.kt`（`PlaybackService` + `NowPlaying` 封装 Media3） |
| `Services/NotificationService.swift` | `util/ReminderService.kt` |
| `Services/AIService.swift` | `data/AIService.kt` |
| `Services/AutoBackup.swift`、`BackupDocument.swift`、`SyncCore/SyncService`（仅本地备份部分） | `util/AutoBackup.kt`、`data/importer/BackupManager.kt`、`ui/screens/DataSettingsScreen.kt` |
| `Services/HandwritingOCRService.swift` | `ui/screens/NoteScreens.kt` 内 ML Kit `digital-ink-recognition`（日语模型）+ 可选 AI 校正 |
| `Services/SearchIndex/SearchFuzzyMatcher/SearchTextNormalizer` | `data/ContentRepository.kt`、`ui/screens/WordScreens.kt`（`SearchScreen`） |

## 4. 液态玻璃（AndroidLiquidGlassView）实际使用位置

统一封装在 `ui/components/LiquidGlass.kt`：`GlassBackdrop`（AndroidView 互操作，把 `LiquidGlassView` 加入 overlay 层并 `bind` 内容 ComposeView 作为采样源；`onGloballyPositioned` 同步位置/尺寸/圆角）。折射参数通过字段设为 12dp 高度 / 8dp 偏移（库 setter 下限 20dp 会让小胶囊把前景文字折射出重影），色散 0.22，无模糊（保持前景文字清晰），浅色白色 tint / 深色深灰 tint。

1. `GlassIconButton`（`Components.kt`）：38dp 圆形玻璃按钮（顶栏搜索/排序/日历/更多/返回、首页 44dp 设置按钮等），带 6dp 投影。
2. `GlassCapsule`（`Components.kt`）：底部悬浮标签栏（`AppNav.kt` `BottomGlassBar`，62dp 胶囊 + 选中胶囊底 + 10dp 投影）、平板左侧导航栏 `LeftGlassRail`。
3. 页面内直接使用 `GlassBackdrop` 的胶囊：Setup「跳过」、真题顶栏「真题」、设置页「完成」、计划设置返回按钮（`GlassIconButton`）。
4. `GlassCard`：保留给模态卡片/悬浮面板（当前未在列表项使用）。

**不使用玻璃的区域**：`LazyColumn` 列表项、正文卡片、对话框/输入框。

## 5. Android 12（API 31–32）降级差异与平台差异

| 项目 | iOS 行为 | Android 实现 / 降级 |
| --- | --- | --- |
| 液态玻璃 | UIKit / SwiftUI 系统材质（iOS 26 `.glassEffect(.regular)`） | API 33+：`AndroidLiquidGlassView` AGSL 真实折射 + 色散 + 色调（Android 17 真机验证）；API 31–32：`GlassBackdrop` 内降级为半透明白色/深灰竖向渐变 + 0.5dp 高光描边（无折射/模糊）。不引入第二套玻璃库。 |
| 桌面角标 | `UIApplication.shared.applicationIconBadgeNumber` | Android 无统一角标计数 API：用 `NotificationChannel.setShowBadge(true)` + 常驻通知 `setNumber(count)`；是否显示数字由厂商桌面决定（部分厂商不显示数字，仅显示圆点）。 |
| 通知权限 | 系统弹窗 | Android 13+ 需 `POST_NOTIFICATIONS` 运行时权限；拒绝时弹「无法开启提醒 / 请在系统设置中允许 NihonList 发送通知…」并跳转应用通知设置；Android 12 自动允许。 |
| 每日提醒定时 | `UNCalendarNotificationTrigger` | `AlarmManager.setExactAndAllowWhileIdle`（`SCHEDULE_EXACT_ALARM`；无精确闹钟权限时退化为 `setAndAllowWhileIdle`，可能延迟数分钟）；开机后 `BootReceiver` 恢复。 |
| 后台/锁屏播放 | `AVAudioSession` + `MPNowPlayingInfoCenter` | Media3 `ExoPlayer` + `PlaybackService : MediaSessionService`，通知栏媒体控制与锁屏控制由 Media3 自动生成。 |
| 真人发音 / TTS 合成发音 / 例句音频 | `AVAudioPlayer` | 先从 Cloudflare R2 下载 mp3（NHK 标准词 `nhk/<id>.mp3`、扩展词 `words/<id>.mp3`、例句/语法 `example_audio_map.json`/`grammar_audio_map.json`）缓存到 `files/audio`；失败回退系统 `TextToSpeech(ja-JP)`。若设备无日语 TTS 语音，朗读按钮不发音（同 iOS `japaneseTTSAvailable` 判断）。 |
| 手写识别 OCR | Vision / 自训练流程（`HandwritingOCRService`） | ML Kit Digital Ink Recognition 日语模型（`digital-ink-recognition:18.1.0`，首次使用联网下载模型）；参考 `wieluk/ductus`（Rust + ONNX，无法嵌入 Android），改用 ML Kit + 可选 AI 文本校正。 |
| 备份 / 自动备份 | iCloud / WebDAV 同步、文件 App 导出 | 不做在线同步（按需求）；使用 SAF 导出/导入 JSON（兼容 iOS 备份格式），每日首次保存自动写入 `Android/data/com.nihonlist.app/files/Documents/NihonList/Backups/NihonList-backup.json`。 |
| AI Key 存储 | Keychain | DataStore 本地存储（不加密；Android 无同等 Keychain，应用沙箱内保存）。 |
| 平板/宽屏适配 | `horizontalSizeClass == .regular`：300pt 侧栏 + 全屏呈现 | `BoxWithConstraints ≥ 600dp`：底部标签栏切换为左侧 84dp 液态玻璃导航栏；`ExamDetailScreen`/`KanaScreen`/`StorageScreen` 等使用栅格与 `weight(1f)` 弹性布局。 |
| 触感反馈 | `UIImpactFeedbackGenerator` | 未单独封装 Haptic（Compose 无直接等价物，保持轻量点击反馈）。 |
| 文件可见性 | 「文件」App 可见 | 自动备份位于应用外部文件目录，需通过系统文件管理器或分享导出查看。 |

## 6. 本轮（1.1.0）已完成的功能对齐

- 真题在线作答整套：R2 拉取 `exams/<tag>/<examID>.json.gz`、练习模式、考试模式（倒计时/暂停/恢复/交卷判分/答题记录）、答题卡、错题归集、收藏本题、单题 AI 解析、整套听力片段下载与播放。
- 五十音表 + 笔顺卡片（KanjiVG 路径解析、逐笔动画、上一笔/重播/下一笔、平/片假名切换、点按发音）。
- 存储空间页（词库/例句/语法/试卷/整套听力/逐题片段/配图的预下载、进度、取消、删除与占用统计）与学习数据页（8 类数据单独清除）。
- 设置首页按 iOS 分组重写：学习、交互与反馈、每日计划提醒（权限拒绝弹窗）、词典与 AI、发音、数据、关于。
- 本地备份与重置：SAF 导出/导入、每日自动备份、重置全部数据。
- 发音体系：词库真人/TTS 发音、例句与语法音频缓存、语法朗读文本清洗、听写后台播放（Media3）。
- 句子结构解析页（含历史记录、搜索、清空）。
- 笔记本：列表/搜索/新建随记，编辑器标题/标签/正文/Markdown 预览，手写画板（笔迹持久化、清空确认）、ML Kit 日语手写识别（可选用 AI 校正）。

## 7. 已知未完全对齐（后续可继续打磨）

- 笔记本已实现搜索、标签筛选、置顶、分享 Markdown；按范围（单词/语法/真题/全部）分类视图与手写内容搜索未做。

- 宽屏适配：全站左侧玻璃导航栏 + 响应式内容；记单词页（WordsScreen）与记语法页（GrammarScreen）已实现 300dp 侧栏（日切换/进度/任务列表）+ 右侧主屏双栏；真题首页也已实现 300dp 侧栏（级别分类 + 真题记录入口）+ 右侧当前级别试卷列表双栏。
- 手写笔记已支持分享 Markdown；PDF 导出、手写校正弹窗、多页画布与缩放还原未实现（当前为单页画布）。
- 部分第一版遗留的个别二级页面（听写/拼词/AI 设置等）的副标题文案已清理 Android 自造说明，但与 iOS 逐字对齐仍需再走查一遍。

## 8. 本轮补充（About 页文案对齐）

- `AboutScreen` 按 iOS `AboutView.swift` 重写：图标「日」+ NihonList + 版本 1.1.0 + 标语「把 JLPT 备考，变成每天可完成的一小步。」；「项目介绍」使用 iOS 原文（仅将 iPhone 与 iPad 改为 Android 手机与平板、去除 iCloud Drive 同步表述，属平台差异）；「查看源代码」github.com/cayww/NihonList；「开源许可与词库来源」及许可清单。

## 9. 本轮补充（听写页控件对齐）

- `DictationScreen` 补齐 iOS `DictationView` 底部控件：上一题 / 播放暂停 / 下一题 + 随机 / 播放列表 / 重播；「播放列表（N）」弹窗列出当前词单全部单词，高亮当前词、点击跳转并重播；随机切词跳过当前词立刻切词。

## 10. 本轮补充（拼句标题 + 听写单语显示）

- 语法拼句页顶栏/标题改为 Swift 原文「拼句模式」。
- 听写页播放设置新增「显示内容 / 单语显示」：双语 / 只显示日语 / 只显示中文（复用 `AppSettings.dictationContentMode`）；按 iOS 逻辑，只显示日语时隐藏释义、只显示中文时隐藏单词，点按后可临时显示。

## 11. 本轮补充（真机截图核对 + 液态玻璃落地）

- 液态玻璃：由 Mochi 壳改为 AndroidLiquidGlassView 1.0.3 真实折射玻璃（依赖 1.1.0 需要 compileSdk 37，本地 SDK 最高 36，故用 API 相同的 1.0.3）；采样源为内容 ComposeView，玻璃 View 挂在 overlay 层。
- 首次引导 `SetupScreen` 按 iOS `SetupView` 重写：右上角玻璃「跳过」、引导说明卡、学习内容开关、单词/语法内容来源行（更改）、滚轮数量 + 划分摘要 + 乱序/正序分段、复习间隔菜单、底部固定「开始学习」；来源选择改为全屏弹层（`PlanSourcePickerSheet`，对应 `PlanSourcePickerSheet`）。
- 首页 `HomeScreen` 按 iOS `HomeView` 重写：固定页头（标题 + JLPT 倒计时 + 玻璃设置按钮）、今日计划主卡（空计划/任务进度/骨架占位/CTA）、本周打卡、学习本（5 入口 + 数量）、工具箱（5 入口）、悬浮玻璃标签栏。
- 单词 / 语法 Tab 无计划时直接显示「新建单词计划 / 新建语法计划」来源选择页（对应 iOS `NewPlanFlowView`）；`NewPlanScreen` 改为「计划设置」页（来源信息 + 分组配置 + 底部开始学习 + 今日已打卡确认弹窗）。
- 真题 Tab 按 iOS `ExamStudyView` 手机端重写：玻璃顶栏（搜索/排序/「真题」胶囊/真题成绩/更多）+ N1–N5 级别 Chips + 「N1 · N 套真题」小标题 + 分组卡片列表（红色级别方框）。
- 设置首页：顶栏改为居中标题 + 玻璃「完成」胶囊；开关配色改为朱红（与 iOS tint 一致）。
- 修复：`PlanSourceOption.extended` 大小写比较导致标准库列表混入扩展库条目；`PlanSources` 语法级别标题「语法 N5」改为 iOS 原文「JLPT N5」；计划来源加载在词库未就绪时重试，避免首次引导空白。
- 真机核对范围：仅手机端（vivo V2307A，Android 17）；iPhone（iOS 27.3）NihonList 为权威对照。平板布局、二级页面（单词详情、语法详情、听写、拼词、真题作答、笔记、统计等）尚未逐页核对。

## 12. 本轮补充（手机端二级页面核对）

- 学习统计 `StatsScreen`：顶栏改居中标题 + 玻璃「完成」；分段改为 iOS 样式「汇总/单词/语法/真题」；统计卡改左对齐（14sp 标题 + 26sp 半粗数值 + 单位）；顺序调整为 今日学习计划 → 统计网格 → 学习报告（仅汇总，近 7 天/近 30 天分段，数值在上标签在下）→ 测试结果分析/最近考试 → 打卡日历；移除自造说明小字。
- 五十音表 `KanaScreen`：顶栏居中标题 + 玻璃「完成」；平/片假名改 iOS 分段；移除自造的「点击显示笔顺弹窗」文案与多余开关，只保留「点按任意假名查看笔顺与发音」。
- 全局搜索 `SearchScreen`：顶栏居中标题 + 玻璃「完成」；搜索框改 iOS 圆角白底样式与原文占位符「搜索单词、语法、生词本、笔记、真题…」；范围 Chips 补齐 全部/单词/语法/错题与收藏/笔记/真题；空态改为「可搜索内容」说明卡（5 行彩色图标说明）；补上错题与收藏、真题标题的搜索。
- 真题成绩 `ExamRecordsScreen`：重写为 iOS 样式——居中标题「真题成绩」+ 玻璃「完成」；空态为三格占位统计（考试次数/平均得分/最高得分）+ 图标 + 「暂无成绩统计」；有记录时显示统计三格、累计答对/作答正确率汇总行与记录卡。
- 句法解析 `SentenceAnalysisScreen`：顶栏居中标题 + 左侧历史按钮 + 玻璃「完成」。
- 仍未逐页核对：生词本/语法本/错题本/收藏本/笔记本列表与编辑器、单词/语法详情、听写/拼词/拼句、真题概览与作答页、单词/语法/发音/词典/AI/存储/备份/学习数据设置子页、关于页；平板布局与 Android 12 降级未实测。

## 13. 本轮补充（子页面顶栏统一）

- `SubPageBar`（`ui/components/Components.kt`）统一改为 iOS 导航栏样式：左侧 38dp 液态玻璃圆形返回按钮、标题居中、右侧保留调用方 actions；所有使用 SubPageBar 的子页面（语法/单词设置、在线词典、AI 释义、发音、存储空间、备份与重置、学习数据、关于、详情页等）自动生效。
- 在线词典页移除自造说明小字「单词详情页会按顺序显示已启用的词典入口，点击后跳转系统浏览器查询。」
- 仍与 iOS 存在结构差异、待后续重写：语法设置/单词设置（iOS 为「显示模式 / 点击行为」菜单行 + 说明 footer，Android 仍为分段 chips + 单选列表）、在线词典（iOS 为勾选圆圈行 + 「添加在线词典」，Android 为开关 + 「恢复默认词典」）。

## 14. 本轮补充（单词/语法设置与在线词典重写）

- `WordSettingsScreen` / `GrammarSettingsScreen` 按 iOS `WordSettingsView` / `GrammarSettingsView` 重写：`FormSectionHeader` + `IosFormCard` + `MenuPickerRow`（左侧标签、右侧强调色当前值 + 上下箭头、弹出菜单），显示模式（非双语时追加单语样式）与点击行为两行，footer 使用 Swift 原文 `detail`；删除 Android 自造的「双语：同时显示日语与释义…」等说明。
- `DictionarySettingsScreen` 按 iOS `DictionarySettingsView` 重写：居中标题 + 玻璃返回 + 右上角「编辑」；分组头「已启用 N 个」；行内为勾选圆圈（`checkmark.circle.fill` / `circle`）+ 名称 16sp + URL 14sp 次要色，点按切换启用；编辑态自定义词典显示删除图标；底部「添加在线词典」弹窗（名称 / 链接需含 `@word@`，错误文案与 iOS 一致）。
- 真机截图复核：语法设置、在线词典与 iOS 结构一致。

## 15. 本轮核对（设置子页：发音 / 存储空间 / 学习数据 / 备份与重置 / 关于）

- 真机截图对照结论（iOS 左 / Android 右）：发音（系统发音 + 语速滑杆 + 试听按钮 + footer）、存储空间（已下载资源 / 词库发音 / 例句发音 / 语法发音 / 真题资源分段与各下载行）、学习数据（单词 / 语法 / 题目 / 笔记 四组清除行）、备份与重置（数据备份导出导入 / 自动备份到「文件」 / 重置全部数据；iOS 的 iCloud 同步为平台差异，Android 不做）、关于（图标 + 名称 + 版本 + 标语 + 项目介绍 + 查看源代码 + 开源许可与词库来源）结构与文案基本一致，无需改动代码。
- 仅记录两处细微差异：存储空间顶部在无缓存时 Android 显示「暂无离线资源 0 B」（iOS 固定「已下载资源 X MB」）；关于页 iOS 版本号为 1.0.0 而 Android 为 1.1.0（各自构建版本），iOS 有「核心体验」四宫格而 Android 未实现该区块。

## 16. 本轮修正（消除与 iOS 的残留差异）

- 语法设置：iOS `GrammarSettingsView` 只有「显示模式」一行（无「单语样式」），已移除 Android 多出的单语样式行；仅单词设置保留单语样式（与 `WordSettingsView` 一致）。
- 关于页按 `AboutView` 重写：74pt 图标 + 名称 + 朱红版本胶囊（1.1.0）+ 标语；「项目介绍」卡（朱红竖条标签 + 粗体标题 + 正文 + 隐私说明）；新增「核心体验」四宫格（列表式学习 / 遗忘曲线复习 / 多样化练习 / 数据留在本机）；「开源与许可」改为两行入口（查看源代码 → 打开 GitHub；开源许可与词库来源 → 弹窗展示许可清单，副标题「代码 MIT · 第三方内容另附许可」）。
- 存储空间复核：顶部为「已下载资源 + 字节数」与 iOS 原文「未预下载也可正常学习，使用时会自动按需下载并缓存。」，真题资源默认级别 N1 与 iOS 一致，无需修改。
