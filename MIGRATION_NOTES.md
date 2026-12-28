# NihonList Android 迁移说明（SwiftUI → Jetpack Compose）

本文档记录 iOS 版 NihonList（SwiftUI）迁移为原生 Android 应用（Kotlin + Jetpack Compose）的对应关系、液态玻璃（Mochi Compose）实际使用位置、Android 12 降级差异与已知未迁移项。

- 仓库结构：**monorepo**。iOS 代码保持在仓库根目录（`Sources/`、`NihonList.xcodeproj` 等）**只读参考**，未做任何修改；Android 工程位于 `android/`。
- Android 工程坐标：`com.nihonlist.app`，`minSdk 31`（Android 12），`targetSdk 36` / `compileSdk 36`，Kotlin `2.3.21`，AGP `8.13.2`，Gradle `8.14.3`，JDK 17。
- UI：Jetpack Compose（Material 3）+ Navigation Compose；无 Flutter / React Native 等跨平台框架。
- 状态：`ViewModel`（`AppViewModel`）+ `StateFlow`（`AppStore.state` / `ui` / `settings`）；跨配置变更保留的页面局部状态（筛选、排序、对话框、当前标签等）使用 `rememberSaveable`。
- 持久化：Room（`nihonlist.db` v1，18 张表）存词汇、语法、词状态、计划、打卡、错题本、笔记、AI 缓存、测验统计、学习会话、真题记录等结构化数据；DataStore Preferences（`nihonlist_settings`）存用户偏好（整包 JSON 序列化到 `settings.json` 键）。
- 构建：
  ```bash
  cd android
  export JAVA_HOME=<JDK 17>  ANDROID_HOME=<Android SDK (platforms;android-36, build-tools;36.0.0)>
  ./gradlew :app:assembleDebug   # 产物：android/app/build/outputs/apk/debug/app-debug.apk
  ```
  已在 JDK 17 + Android SDK Platform 36 + Build-Tools 36.0.0 下验证 `:app:compileDebugKotlin` 与 `:app:assembleDebug` 均 `BUILD SUCCESSFUL`。

---

## 1. 目录结构（Android）

```
android/app/src/main/
├── AndroidManifest.xml
├── assets/
│   ├── data/    vocab.json  vocab_ext.json  vocab_collections(.ext).json  grammar.json  grammar_ext.json
│   │            grammar_spelling_bank.json  exams_index.json  kana_strokes.json  opencc_t2s.json  opencc_jp_shinjitai.json
│   └── kana/    kana-*.mp3（147 个假名发音，来自 iOS 资源）
├── java/com/nihonlist/app/
│   ├── NihonListApplication.kt     # AppContainer + AppViewModel
│   ├── MainActivity.kt             # enableEdgeToEdge + NihonListTheme + NihonListApp
│   ├── AppStore.kt                 # 状态机（对应 iOS Models/AppStore.swift）
│   ├── data/
│   │   ├── Models.kt               # 全部数据模型（@Serializable）
│   │   ├── TextUtils.kt            # SearchTextNormalizer / SpellingForm / SeededRng
│   │   ├── ContentRepository.kt    # 词库/语法库/合集/扩展库/题库（assets → Room 首启导入 + 内存缓存）
│   │   ├── AIService.kt            # OpenAI 兼容 chat/completions 调用
│   │   ├── db/AppDatabase.kt       # Room Entity / DAO / Database
│   │   ├── prefs/SettingsStore.kt  # DataStore 设置 + AppSettings
│   │   └── importer/BackupManager.kt  # iOS 兼容备份导入导出 + PlanSources
│   ├── domain/PlanScheduler.kt     # 艾宾浩斯任务编排（与 iOS 同规则）
│   ├── util/SpeechController.kt    # 系统 TTS(ja-JP) + assets mp3 播放
│   └── ui/
│       ├── theme/Theme.kt          # AppPalette / AppType / NihonListTheme（MochiTheme）
│       ├── components/Components.kt# 通用组件（玻璃按钮、卡片、进度条、选择对话框、Toast…）
│       ├── nav/AppNav.kt           # Routes + NavHost + 底部玻璃 Tab 栏
│       └── screens/                # 逐屏页面（见第 3 节）
```

---

## 2. SwiftUI → Compose 映射规则与落地方式

| SwiftUI | Compose | 落地说明 |
|---|---|---|
| `VStack` | `Column` | 全局 |
| `HStack` | `Row` | 全局 |
| `ZStack` | `Box` | 全局 |
| `List` / `ForEach` | `LazyColumn` + `items` / `itemsIndexed` | 所有列表页（词单、语法单、生词本、语法本、错题本、搜索结果、计划库、真题列表、已掌握等）均为 `LazyColumn`，未用普通 `Column` 替代 |
| `GeometryReader` | `BoxWithConstraints` | 本迁移的各页面未需要几何读取（单词行左右半区点击用 `onSizeChanged` 记录行宽 + `pointerInput` 判断 x 坐标，等价实现点击行为） |
| `@State` | `remember { mutableStateOf() }` / `rememberSaveable` | 筛选、排序、对话框、输入文本、播放状态等用 `rememberSaveable` |
| `@Observable` / `ObservableObject` | `ViewModel` + `StateFlow` | `AppViewModel` 暴露 `store.state / ui / settings / contentVersion` |
| `@EnvironmentObject store` | `AppViewModel.store` | 每屏参数 `vm: AppViewModel` |
| `ScrollView(.horizontal)` | `Row(Modifier.horizontalScroll(rememberScrollState()))` | 任务胶囊、筛选 chip、词典入口等 |
| `.task` / `onAppear` | `LaunchedEffect` / `produceState` | 听写播放循环、题库载入、真题索引载入 |
| `sheet` / `fullScreenCover` / `alert` | `Dialog` / `AlertDialog`（平台组件） | 来源选择、显示与点击、日历、筛选、排序、编辑释义、笔记、导入等 |
| `UserDefaults` / `@AppStorage` | DataStore（`SettingsStore`） | 字段与 `UserSettingsDefaults` 一一对应 |
| SwiftData / SQLite | Room | 见 `data/db/AppDatabase.kt` |
| `AVSpeechSynthesizer` | `android.speech.tts.TextToSpeech`（`ja-JP`） | `SpeechController`；语速映射 `speechRate × 1.6`（0.45 → 0.72，对应 iOS `AVSpeechUtteranceDefaultSpeechRate` 附近） |
| `AVAudioPlayer`（kana mp3） | `MediaPlayer`（assets fd） | `SpeechController.playAsset` |

**弹性 Row 保护**：所有「文本/列 + 固定按钮/徽章」的行（标题栏、今日模块行、计划卡、错题卡、已掌握行、笔记/释义按钮行等）弹性侧都写了 `Modifier.weight(1f)`，固定侧不参与权重分配，避免 Compose 里固定元素被挤压。

**随机数**：`SeededRng`（SplitMix64）按位复刻 iOS；乱序计划在 Android 上的 `shuffle` 采用「取模」而非 Swift 的 Lemire 乘高位算法，**同一 seed 在两端生成的顺序可能不同**（仅影响新建乱序计划的初始排列，不影响计划键、任务与复习规则；如需跨端逐词一致请以 iOS 生成的计划为准，或导入 iOS 备份）。

**搜索归一化**：`SearchTextNormalizer` 顺序与 iOS 一致：NFKC → 日文新字体/繁转简（OpenCC 词表来自 assets）→ 片假名转平假名 → 小写；`SpellingForm.normalizedAnswer` 与 iOS 相同规则。

---

## 3. SwiftUI 文件 ↔ Compose 文件对照表

### 3.1 App / Models / Theme / Services

| iOS（Swift） | Android（Kotlin） | 状态 |
|---|---|---|
| `App/NihonListApp.swift` | `NihonListApplication.kt` + `MainActivity.kt` | 已迁移 |
| `App/RootView.swift` | `ui/nav/AppNav.kt`（`NihonListApp`、`Routes`、底部 Tab） | 已迁移（4 Tab：首页/单词/语法/真题） |
| `Models/Models.swift` | `data/Models.kt` | 已迁移 |
| `Models/AppStore.swift` | `AppStore.kt` + `domain/PlanScheduler.kt` | 核心状态机已迁移 |
| `Models/BookSort.swift` | `domain/PlanScheduler.kt`（`sortWords` / `visibleWords` 等） | 已迁移（5 种排序） |
| `Models/GrammarModels.swift` | `data/Models.kt`（GrammarPoint/Sense/Example/Comparison…） | 已迁移 |
| `Models/SpellingForm.swift` | `data/TextUtils.kt`（`SpellingForm`） | 已迁移 |
| `Models/UserSettingsDefaults.swift` | `data/prefs/SettingsStore.kt`（`AppSettings`） | 已迁移（字段键名一致） |
| `Models/AIProvider.swift` | `data/Models.kt`（`AIProvider`） | 已迁移 |
| `Models/PlanSource.swift` | `data/importer/BackupManager.kt`（`PlanSources.all`） | 已迁移 |
| `Models/VocabStore.swift` | `data/ContentRepository.kt` | 已迁移（标准库首启入 Room；扩展库按需 assets 内存解析） |
| `Models/ExamModels.swift`、`ExamDetailPresenter.swift` | `data/Models.kt`（`WrongBookEntry` / `ExamRecord` / `ExamIndexEntry`） | 仅数据模型；在线作答逻辑未迁移（见第 5 节） |
| `Theme/Theme.swift` | `ui/theme/Theme.kt`（`AppPalette` / `AppType` / `NihonListTheme`） | 已迁移（色值：accent 亮 `#B23A27` / 暗 `#F07A62`，doneGreen 亮 `#2F7D4F` / 暗 `#5FC785`，softFill、separator 等按 iOS 取色） |
| `Services/SearchTextNormalizer.swift` | `data/TextUtils.kt`（`SearchTextNormalizer`，`init(context)` 载入 OpenCC 表） | 已迁移 |
| `Services/SQLiteDatabase.swift` | `data/db/AppDatabase.kt`（Room） | 已迁移（表结构对应 PersistedState 各字段） |
| `Services/BackupDocument.swift` + `AutoBackup.swift` | `data/importer/BackupManager.kt` | 导入/导出 JSON 已迁移且兼容 iOS `BackupArchive`（含 2001 参考日期、UInt64 seed、设置快照）；iCloud/WebDAV 与自动备份未迁移 |
| `Services/SpeechService.swift` | `util/SpeechController.kt`（系统 TTS） | 部分迁移：仅系统 TTS + kana mp3；NHK 真人发音包、TTS 合成发音、例句音频缓存未迁移 |
| `Services/AIService.swift` | `data/AIService.kt` | 已迁移（OpenAI 兼容 chat/completions，支持 DeepSeek/千问/Kimi/智谱/硅基流动/OpenAI/自定义） |
| `Services/GrammarSpellingBank.swift` | `ContentRepository.spellingBank()` + `GrammarSpellingScreen` | 已迁移（题库数据 `grammar_spelling_bank.json` 全量打包） |
| `Services/NotificationService.swift` | `SettingsStore` 仅保存 `reminderEnabled/Hour/Minute/appBadgeEnabled` | **未迁移调度**（无通知/角标） |
| `Services/AudioCache / ExampleAudioCache / GrammarSpeech / NowPlayingCenter` | `util/SpeechController.kt`（系统 TTS 替代朗读） | 缓存与后台播放中心未迁移 |
| `Services/SyncCore / SyncService / LocalNetworkAuthorizer` | — | 未迁移（云同步） |
| `Services/KeychainStore.swift` | DataStore（`aiApiKey` 明文存 `settings.json`） | 有差异（见第 5 节） |
| `Services/HandwritingOCRService.swift`、`SearchIndex`、`SearchFuzzyMatcher`、`StoredZip`、`ResourceHost`、`Exam*Cache/Loader/Store/Resolver/PictureStore/AudioPlayer/ClipStore` | — | 未迁移（对应手写 OCR、索引、真题资源下载/播放） |

### 3.2 Views

| iOS（SwiftUI） | Android（Compose） | 状态 |
|---|---|---|
| `Views/MainStudyView.swift` | `ui/nav/AppNav.kt`（底部 Tab + NavHost） | 已迁移 |
| `Views/HomeView.swift` + `TodayPlanModuleRow.swift` | `ui/screens/HomeScreen.kt` | 已迁移 |
| `Views/SetupView.swift` + `PlanSetupViews.swift` | `ui/screens/SetupScreen.kt` + `ui/screens/PlanScreens.kt`（`NewPlanScreen`） | 已迁移（`PlanConfigCard` / `SourcePickerDialog` 复用） |
| `Views/StudyView.swift` | `ui/screens/StudyScreen.kt`（`WordsScreen`、`WordRow`、`DisplayClickDialog`、`PlanCalendarDialog`、`KnownListDialog`） | 已迁移 |
| `Views/GrammarPlanView.swift` + `GrammarView.swift` + `GrammarPlanSheet.swift` + `PlanSheet.swift` | `ui/screens/GrammarScreens.kt`（`GrammarScreen`、`GrammarRow`） + `StudyScreen.kt`（`PlanCalendarDialog` 共用） | 已迁移 |
| `Views/GrammarDetailView.swift` | `ui/screens/GrammarScreens.kt`（`GrammarDetailScreen`） | 已迁移 |
| `Views/DictionarySheet.swift` | `ui/screens/WordScreens.kt`（`WordDetailScreen`） | 已迁移（释义编辑、生词本、已掌握、不会程度 ±、AI 释义、例句朗读、在线词典、笔记） |
| `Views/QuizView.swift` | `ui/screens/PracticeScreens.kt`（`QuizScreen`，范围 当前词单/弱项词/生词本/全部计划词 × 看词选义/看义选词/听音选义） | 已迁移 |
| `Views/DictationView.swift` | `ui/screens/PracticeScreens.kt`（`DictationScreen`） | 已迁移（前台播放） |
| `Views/SpellingView.swift` | `ui/screens/PracticeScreens.kt`（`SpellingScreen`） | 已迁移（総仮名/漢字表記 × 点选/输入） |
| `Views/GrammarQuizView.swift` | `ui/screens/GrammarScreens.kt`（`GrammarQuizScreen`） | 已迁移 |
| `Views/GrammarSpellingView.swift` | `ui/screens/GrammarScreens.kt`（`GrammarSpellingScreen`） | 已迁移（点选拼句，提示/检查/下一题/汇总） |
| `Views/WordbookView.swift` | `ui/screens/WordScreens.kt`（`WordbookScreen`） | 已迁移 |
| `Views/GrammarBookView.swift` | `ui/screens/GrammarScreens.kt`（`GrammarBookScreen`） | 已迁移 |
| `Views/KnownListView.swift` | `ui/screens/WordScreens.kt`（`KnownListScreen` + `KnownListDialog`） | 已迁移 |
| `Views/WrongBookView.swift` | `ui/screens/WordScreens.kt`（`WrongBookScreen`，错题本/收藏本双 Tab） | 已迁移（只读 + 展开 + 删除；真题作答入口未迁移） |
| `Views/StudySearchView.swift` + `SearchView.swift` + `SearchField.swift` | `ui/screens/WordScreens.kt`（`SearchScreen`） | 已迁移（范围：全部/单词/语法 + 笔记） |
| `Views/StatsView.swift` | `ui/screens/StatsScreen.kt` | 已迁移（范围切换、今日打卡、统计卡、打卡日历、学习报告近7/30天、测试结果分析、最近考试） |
| `Views/SettingsView.swift` + `SettingsComponents.swift` | `ui/screens/SettingsScreens.kt`（`SettingsScreen`） | 已迁移 |
| `Views/WordSettingsView.swift` | `ui/screens/SettingsScreens.kt`（`WordSettingsScreen`） | 已迁移 |
| `Views/GrammarSettingsView.swift` | `ui/screens/SettingsScreens.kt`（`GrammarSettingsScreen`） | 已迁移 |
| `Views/PronunciationSettingsView.swift` | `ui/screens/SettingsScreens.kt`（`PronunciationSettingsScreen`） | 部分迁移（语速 + 试听 + 提醒/角标设置仅存储） |
| `Views/AISettingsView.swift` | `ui/screens/SettingsScreens.kt`（`AISettingsScreen`） | 已迁移（服务商/地址/Key/模型/测试连接/保存） |
| `Views/DictionarySettingsView.swift` + `OnlineDictionaryWebView.swift` | `ui/screens/SettingsScreens.kt`（`DictionarySettingsScreen`） | 已迁移（词典开关 + 恢复默认；点击用系统浏览器打开而非内置 WebView） |
| `Views/DataSettingsView.swift` | `ui/screens/SettingsScreens.kt`（`DataSettingsScreen`） | 部分迁移（导出到剪贴板 / 从剪贴板或粘贴导入 / 重置设置 / 清空全部数据） |
| `Views/StorageSettingsView.swift`、`LearningDataSettingsView.swift` | 合并进 `DataSettingsScreen`（数据概览） | 部分迁移 |
| `Views/AboutView.swift` | `ui/screens/SettingsScreens.kt`（`AboutScreen`） | 已迁移 |
| `Views/KanaTableView.swift` | `ui/screens/SettingsScreens.kt`（`KanaScreen`，清音/浊音半浊音/拗音，点按播放 `kana-*.mp3`） | 已迁移（无笔顺、无特殊音表） |
| `Views/KanaStrokeView.swift` | — | 未迁移（`kana_strokes.json` 已打包） |
| `Views/PlanCenterView.swift` | `ui/screens/PlanScreens.kt`（`PlanCenterScreen`） | 已迁移（切换/立即开始/重新开始/删除/新建） |
| `Views/ExamStudyView.swift` | `ui/screens/ExamScreens.kt`（`ExamScreen`：试卷列表、级别筛选、最新/最早排序） | 部分迁移（无在线作答） |
| `Views/ExamOverviewView.swift` | `ui/screens/ExamScreens.kt`（`ExamOverviewScreen`：试卷信息、历史成绩） | 部分迁移（练习/考试模式入口未迁移） |
| `Views/ExamRecordsView.swift` | `ui/screens/ExamScreens.kt`（`ExamRecordsScreen`） | 已迁移 |
| `Views/ExamDetailView.swift`、`ExamClipPlayerView.swift`、`ExamOverlayHost.swift`、`ExamPaperSearchView.swift`、`ExamPictureView.swift` | — | 未迁移 |
| `Views/NoteEditorView.swift`、`NotePaper.swift`、`NoteExport.swift`、`NoteReferenceCards.swift`、`MarkdownTextEditor.swift`、`MarkdownContentView.swift`、`HandwritingCanvasView.swift`、`HandwritingOCRCorrectionSheet.swift` | 单词/语法详情内的纯文本笔记（`store.saveNote`，键 `word:<id>` / `grammar:<id>`） | 部分迁移（手写/OCR/Markdown 编辑器/导出未迁移） |
| `Views/SentenceAnalysisView.swift` | —（数据表与 `AppStore.saveSentenceAnalysis` 保留） | 未迁移 UI |
| `Views/AdaptivePresentation.swift`、`TodayPlanModuleRow.swift` 等辅助视图 | 对应 Compose 组件在 `ui/components/Components.kt` | — |

---

## 4. 液态玻璃（Mochi Compose）使用位置与降级差异

依赖：`io.github.feice11:mochi-compose:0.3.0`（`ui.feice.mochi.effect.glass.*`、`ui.feice.mochi.theme.*`），未引入任何第二个玻璃库。

**背板源与作用域**
- `ui/nav/AppNav.kt`：`rememberMochiBackdrop(palette.background)` 生成背板；根 `Box(Modifier.mochiBackdropSource(backdrop))` 作为来源；内层 `CompositionLocalProvider(LocalMochiBackdrop provides backdrop)` 向全部页面提供背板，玻璃节点与来源互为兄弟节点（符合 Mochi 的使用约束）。
- 根主题：`NihonListTheme` 设置 `MochiTheme(controller = remember { ThemeController(colorSchemeMode = ColorSchemeMode.System, keyColor = Color(0xFFB23A27)) })`。

**实际使用 Mochi 的位置（仅常驻 UI，均不在列表滚动项上）**
| 位置 | Mochi API | 说明 |
|---|---|---|
| 底部 Tab 导航栏（`AppNav.kt → BottomGlassBar → GlassCapsule`） | `MochiGlassCapsule` | 悬浮胶囊毛玻璃，承载 首页/单词/语法/真题 四个 Tab |
| 顶栏圆形工具按钮（`GlassIconButton`；`HomeScreen` 设置按钮、`WordsScreen` 搜索/日历/更多、`GrammarScreen` 搜索/日历/更多、`WordDetailScreen`/`GrammarDetailScreen` 收藏与朗读按钮、`DictationScreen` 上/播放/下一题） | `MochiGlassCapsule` | 圆形胶囊玻璃按钮 |
| `GlassCard` 容器（`ui/components/Components.kt`） | `MochiGlassSurface` | 已实现并可用；当前页面中的模态卡片以平台 `Dialog`/`AlertDialog` 不透明卡片呈现，未对列表项启用玻璃，避免 RenderEffect 过度绘制 |

**Backdrop 为 null 时的降级**：`GlassIconButton` / `GlassCapsule` / `GlassCard` 在 `backdrop == null` 时自动退回 `palette.glassTint` 半透明纯色 + 细分隔描边（`border`）；不使用第二个液态玻璃依赖库。

**Android 12（API 31–32）与 Android 13+ 的差异**
- Mochi Compose 0.3.0 在 API 31–32 上以 `RenderEffect` 实现系统模糊 + 色彩矩阵；在 API 33+ 上自动使用 AGSL 折射效果（`minSdk 31` 恰好覆盖其两套路径）。
- 因此 Android 12/12L（API 31–32）上的观感是「高斯模糊 + 色调」，没有 Android 13+ 的折射/高光边缘；玻璃层数越多，RenderEffect 离屏渲染开销越大。本项目仅把玻璃用于底部导航栏与顶栏圆形按钮（数量恒定、不随列表滚动），未在 `LazyColumn` 的滚动项上使用 `MochiGlass*`。
- 说明：本迁移环境没有 Android 模拟器/真机，**未在 Android 12 设备上做实测帧率/过度绘制测量**；如 API 31 设备上出现卡顿，可将 `GlassIconButton`/`GlassCapsule` 的 `backdrop` 传 `null` 即切换为半透明纯色降级，或参考素材改用 `Modifier.blur()` + 半透明背景（Compose 原生）实现。
- 系统 TTS 与 kana mp3 播放不依赖玻璃；深色模式通过 `ColorSchemeMode.System` 自动切换 `DarkPalette`。

---

## 5. 已知差异与未迁移项（诚实清单）

### 5.1 已对齐的功能（逐项）
- JLPT N5–N1 分级 + 标准词库（10,654 词）/ 标准语法库（1,335 条）；扩展词库（50,672 词）、扩展语法库（3,319 条）与词书/合集（绿宝书/白宝书/考研/高考/其他等派生书）；首启引导（记单词/记语法开关、来源、词单数量、乱序/正序、复习间隔三预设：标准 1/2/4/7/15、紧凑 1/2/4/7、快速 1/3/7）。
- 计划键（`libraryPrefix + level` / `+ "collection:" + id`、`standard:`/`extended:`）、`tasks(forDay)` 规则（day 天 learn 取 list=day-1，各 offset 的 review 取 list=day-offset，任务 id `n` / `r-N`）、`maxDay = lists.count + maxOffset`、`ceil(count/n)` 切块、sequential 词表按 k 排序。
- 艾宾浩斯复习任务与打卡：完成后 `currentDay+1` 并写打卡；下一天预览（可继续学习）；上一天回看；跳转到已完成日；打卡日历。
- 单词学习：任务胶囊、进度条、筛选（全部/生词本/不会程度≥3/未标记）、5 种排序（初始/高频/假名/随机/不会优先）、3 种显示模式（双语/只日语/只中文）、单语样式（侧滑/隐藏）、4 种点击行为（默认/左侧仅发音/右侧仅发音/仅发音）、不会程度硬度条、长按进详情、已掌握与恢复、TTS 发音。
- 语法学习：同构的任务/打卡/筛选/排序/显示与点击行为、已掌握、语法本、语法测验（弱项/语法本/当前任务 × 看句型选含义/看含义选句型）、拼句练习（题库 6,314 条，点选 + 提示 + 检查 + 正确/错误计数）。
- 单词练习：单词测验（当前词单/弱项/生词本/全部计划词 × 看词选义/看义选词/听音选义，答题后写入 `quizBuckets` 与当天 `wordQuiz*` 统计）、听写模式（TTS 播放当前词单/生词本，重复次数 1–8、间隔 1–15 秒、自动下一个、循环播放、播放中文释义、轻点显示单词/释义、上/播放/下一题）、拼词练习（総仮名/漢字表記 × 点选/输入、按词单/弱项/生词本）。
- 生词本、语法本、已掌握列表/弹窗、错题本（错题/收藏本双 Tab、展开选项与解析、删除）、单词/语法详情（释义、编辑释义、生词本/已掌握、不会程度±、释义覆盖、AI 释义/讲解（真实网络请求 + 缓存）、例句/语法例例句 TTS 朗读、接续/说明/注意/辨析/相似语法跳转、在线词典跳转、纯文本笔记）。
- 全局搜索（去重、NFKC + OpenCC 繁转简/新字体 + 片假名转平假名 + 小写）、学习统计、设置（单词/语法显示与点击、交互与练习、系统发音、AI 释义、在线词典、备份与重置、关于）、五十音图（清音/浊音半浊音/拗音，点按播放 kana mp3）、学习计划中心（切换/延后/立即开始/重新开始/删除/新建）、真题（列表/筛选/排序/概览/历史成绩/记录列表）。
- 备份：导出 JSON 到剪贴板、粘贴或从剪贴板导入；兼容 iOS `BackupArchive`（`state` + `examAnswers` + `examSessions` + `settings`；iOS 2001 参考日 Date 与 UInt64 seed 已兼容解析）；清空全部学习数据恢复首启。

### 5.2 未迁移 / 简化（Android 端不存在对应 UI 或仅存数据）
1. **真题在线作答**：练习模式/考试模式、答题卡、暂停恢复、自动交卷与成绩写入、板块计时、真题听力音频下载与片段播放（`ExamAudioPlayer` / `ExamClipPlayer`）、图片题（`ExamPictureView`）、考试笔记与试卷搜索（`ExamPaperSearchView`）。Android 的真题 Tab 仅提供试卷列表、试卷概览、历史成绩与记录查看（导入 iOS 备份后的历史记录可正常显示）。
2. **手写笔记 / OCR**：`HandwritingCanvasView`（PencilKit 等价）、`HandwritingOCRCorrectionSheet`、`NoteEditorView`、`NotePaper`、`NoteExport`、`NoteReferenceCards`、`MarkdownTextEditor`、`MarkdownContentView`。笔记仅支持单词/语法详情内的纯文本编辑，不支持手写、Markdown 富文本、导出与笔记列表页（首页「笔记」磁贴进入全局搜索页，可在搜索结果中按笔记内容命中并跳转到对应单词/语法详情）。
3. **句子结构解析（AI）**：`SentenceAnalysisView` 页面未迁移；`sentence_analyses` 表与 `AppStore.saveSentenceAnalysis / deleteSentenceAnalysis` 已保留以便后续补齐。
4. **通知与角标**：`NotificationService` 的本地通知、每日提醒调度、App Icon 角标未实现；设置页仅保存 `reminderEnabled / reminderHour / reminderMinute / appBadgeEnabled`。
5. **iCloud / WebDAV 同步与自动备份**：`SyncService / SyncCore / AutoBackup / LocalNetworkAuthorizer` 未迁移；仅手动导出/导入（剪贴板）。
6. **音频相关**：NHK 真人发音包、TTS 合成发音（`GrammarSpeech`、`ExampleAudioCache`、`AudioCache`、`NowPlayingCenter` 后台/锁屏播放）未迁移；朗读统一使用系统 TTS（ja-JP），听写仅在前台播放；kana 的 147 个 mp3 已用于五十音图点按发音。
7. **五十音笔顺**：`KanaStrokeView` 未迁移（`kana_strokes.json` 已打包），五十音图不含笔顺绘制与特殊音（外来音）表。
8. **扩展库持久化差异**：iOS 会把扩展库写入 SQLite；Android 端扩展库按需从 assets 解析到内存缓存（不写 Room），功能等价但扩展库首次进入某级别/词书时会短暂加载；标准库首启写入 Room（`content.version = 1`）。
9. **存储安全**：iOS 的 AI API Key 存 Keychain；Android 端存于本机 DataStore（`nihonlist_settings` 的 JSON 内），未接入 Android Keystore 加密。
10. **合并/简化页面**：`StorageSettingsView`、`LearningDataSettingsView` 合并进「备份与重置」的数据概览；`OnlineDictionaryWebView` 改为用系统浏览器打开词典 URL；`AdaptivePresentation` 的自适应弹窗改为统一 `Dialog`/`AlertDialog`；筛选/排序/显示对话框为统一 `ChoiceDialog`/`DisplayClickDialog`，视觉与 iOS 原生 sheet 略有差异（圆角、间距接近但非逐像素一致）。
11. **页面内细节**：单词详情未单独渲染 `p/n/f/t/o` 等词性/标签字段（释义、例句、词频、级别、accent 已显示）；统计页学习时长仅来自 `study_sessions`（测验/听写/拼词的会话记录，若未产生会话则显示 0 分钟）。
12. **在 Android 12 模拟器上的性能实测**：未执行（构建环境无模拟器），见第 4 节降级方案。

---

## 6. 关键行为等价性说明（便于校对）
- `AppStore.dayKey` 使用 ISO `yyyy-MM-dd`（对应 iOS 日期键）。
- `PlanConfig.DEFAULT_REVIEW_OFFSETS = [15, 7, 4, 2, 1]`；`ReviewPreset`：STANDARD / COMPACT(7,4,2,1) / FAST(7,3,1)。
- 词状态：`WordState{hardness, starredAt, meaningOverride}`；语法状态：`GrammarState{mastered, starred, starredAt, hardness, meaningOverride}`。
- 听写默认值：`repeat=1`、`interval=2.0s`、`autoNext=true`、`loop=false`、`playMeaning=false`；`speechRate` 默认 `0.45`（0.1–0.9）。
- 默认在线词典 6 个：有道 / Weblio 日中中日 / Weblio 国語辞典 / Jisho / Takoboto / 必应（前 4 个默认启用）。
- 错题本条目 `WrongBookEntry` 仅来自真题（`addWrongBookEntry` 已实现，但 Android 暂无真题作答入口，仅能展示/删除/导入 iOS 备份中的条目）。
- `quizBuckets` 键格式 `word:<level>` / `grammar:<level>`，空级别归一为 `未分级`，与统计页「按级别」分析对应。