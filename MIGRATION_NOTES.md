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
| 液态玻璃 | Mochi Compose `io.github.feice11:mochi-compose:0.3.0`（`MochiGlassCapsule` + `rememberMochiBackdrop`/`mochiBackdropSource`） |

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

## 4. 液态玻璃（Mochi Compose）实际使用位置

> ⚠️ 验收说明（2026-12-28）：下列位置目前只是 Mochi 的 API 壳，**实际未呈现液态玻璃折射/模糊效果**。后续改用 AndroidLiquidGlassView（见 `HANDOVER.md` 第 5 节）重做，并同步更新本节与第 5 节降级差异。

统一封装在 `ui/components/Components.kt`，底层均调用 `MochiGlassCapsule(backdrop = ...)`：

1. `GlassCapsule` / `GlassCard`：所有页面的常驻顶栏胶囊、首页/详情头部卡片（`HomeScreen`、`StudyScreen`、`GrammarScreens`、`WordScreens`、`PracticeScreens`、`ExamScreens`）。
2. `GlassIconButton`：顶栏工具按钮（返回/搜索/朗读/更多等）。
3. `BottomGlassBar`（`ui/nav/AppNav.kt`）：手机底部悬浮标签栏；平板宽屏（≥600dp）切换为 `LeftGlassRail` 左侧玻璃导航栏。
4. 根容器 `rememberMochiBackdrop` + `mochiBackdropSource`：整个界面作为毛玻璃来源，玻璃组件作为兄弟节点读取同一 backdrop。

**不使用玻璃的区域**：`LazyColumn` 列表滚动项、正文卡片、对话框/输入框（避免 Android 12 上 RenderEffect 过度绘制）。

## 5. Android 12（API 31–32）降级差异与平台差异

| 项目 | iOS 行为 | Android 实现 / 降级 |
| --- | --- | --- |
| 液态玻璃 | UIKit / SwiftUI 系统材质 | Mochi 0.3.0：API 31–32 为 `RenderEffect` 模糊 + 面色矩阵；API 33+ 自动升级为 AGSL 折射。若设备关闭硬件加速或低端机掉帧，`GlassCapsule` 退化为 `Modifier.blur` + 半透明底色（`Components.kt` 内 fallback 分支），不引入第二套玻璃库。 |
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
