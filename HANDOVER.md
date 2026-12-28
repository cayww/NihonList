# NihonList Android 迁移项目交接文档

> 更新日期：2026-12-28　｜　仓库：`cayww/NihonList`（`main` 最新 `38bff38`）　｜　Android 版本：1.1.0（versionCode 2）

---

## 1. 项目一句话

把 iOS SwiftUI 应用 **NihonList**（JLPT N5–N1 单词 / 语法 / 真题学习应用）1:1 迁移为原生 Android 应用：
**Kotlin 2.3.21 + Jetpack Compose（Material 3）**，`minSdk 31 / targetSdk 36 / compileSdk 36`，monorepo 结构，原 iOS 代码保留只读参考。

```
NihonList/
├── Sources/NihonList/…      # iOS 原项目（只读参考）
├── android/                 # Android 原生工程（唯一改动区）
├── MIGRATION_NOTES.md       # SwiftUI→Compose 对照、玻璃使用位置、Android 12 降级差异
├── HANDOVER.md              # 本文件
└── NihonList-Android-v1.0.0-signed.apk   # 第一版旧包（仅存档）
```

---

## 2. 当前状态结论（先看这里）

| 项目 | 状态 |
|---|---|
| `compileDebugKotlin` | ✅ 通过（`./gradlew --no-daemon :app:compileDebugKotlin`） |
| Release 签名 APK | ❌ 未产出（4GB 构建机 R8 过慢，用户决定自己本地 `assembleRelease`；签名 keystore 在本地 `android/keystore.properties` + `android/signing/`，**未入库**） |
| 真机实测 | ✅ Android 17 真机（vivo V2307A）已截图核对手机端：Setup、首页、单词/语法新建计划、计划设置、真题首页、设置首页；iPhone 真机截图作为权威对照（`compare/` 目录）。❌ Android 12 模拟器未测；平板与二级页面未逐页核对 |
| 液态玻璃效果 | ✅ 已改为 AndroidLiquidGlassView 1.0.3 真实折射玻璃（`ui/components/LiquidGlass.kt` + `MainActivity` overlay 宿主），API 33+ 真机验证；API 31–32 半透明渐变降级。详见 MIGRATION_NOTES 第 4/5/11 节 |
| 功能覆盖面 | ✅ 词表、语法、学习/复习（艾宾浩斯）、测验、听写、拼词、语法拼句、真题在线作答、五十音+笔顺、句子结构解析（AI）、笔记+手写+ML Kit OCR+PDF 导出、每日提醒+角标、本地备份（SAF+自动备份）、存储空间管理、发音（NHK 音频/TTS/例句缓存/Media3 后台播放）、平板适配 |
| 文案对齐 | ⚠️ 重点页（首页、设置、关于、听写、拼词、拼句）已按 Swift 原文改；其余二级页面未逐字走查 |
| MIGRATION_NOTES 文件对照 | ⚠️ `Views/` 59 个 Swift 文件只明确覆盖约 34 个，需补全 |

---

## 3. 工程与构建

### 3.1 环境

- JDK 17：`/home/user/toolchain/jdk-17.0.21.1+2`
- Android SDK：`/home/user/toolchain/sdk`
- Gradle Wrapper 8.14.3（仓库自带）
- 构建机只有 4GB 内存 → **禁止并发/守护进程**，统一 `--no-daemon`，一次只跑一个 Gradle

### 3.2 常用命令

```bash
cd NihonList/android
export JAVA_HOME=/home/user/toolchain/jdk-17.0.21.1+2
export ANDROID_HOME=/home/user/toolchain/sdk
export PATH=$JAVA_HOME/bin:$PATH

# 编译检查（约 2.5–3 分钟）
./gradlew --no-daemon :app:compileDebugKotlin

# 调试包（本地推荐先装这个验证）
./gradlew --no-daemon :app:assembleDebug

# 签名发布包（需本地已有 android/keystore.properties + signing/nihonlist-release.jks）
./gradlew --no-daemon -Dorg.gradle.jvmargs="-Xmx2300m -XX:MaxMetaspaceSize=512m" \
  -Dkotlin.compiler.execution.strategy=in-process :app:assembleRelease
```

### 3.3 推送

```bash
git add -A
git -c user.name="NihonList Android Migration" -c user.email="android@nihonlist.local" commit -m "…"
GIT_SSH_COMMAND="ssh -i ~/.ssh/nihonlist_deploy -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new" \
  git push git@github.com:cayww/NihonList.git main
```

---

## 4. 代码地图（`android/app/src/main/java/com/nihonlist/app/`）

| 模块 | 关键文件 | 说明 |
|---|---|---|
| 入口 | `NihonListApplication.kt`、`MainActivity.kt` | `AppViewModel` 持有 store / speech / wordAudio / exampleAudio / content / prefs |
| 状态 | `AppStore.kt` | 全局 state（StateFlow）、学习日切换、任务、收藏、错题、笔记、统计、设置更新 |
| 数据模型 | `data/Models.kt`、`data/ExamModels.kt` | DisplayMode 等枚举、VocabWord / GrammarPoint / UserNote / 试卷模型 |
| 内容仓库 | `data/ContentRepository.kt`、`data/ExamPaperLoader.kt` | 内置词库/语法加载；R2 试卷/听力/片段按需下载与缓存（`files/exam-*`） |
| 数据库 | `data/db/AppDatabase.kt` | Room：词状态、语法状态、计划、杂项（收藏/笔记等）DAO |
| 偏好 | `data/prefs/SettingsStore.kt` | DataStore：`AppSettings`（语速、提醒、角标、自动备份、显示模式、词库、AI 等） |
| 备份 | `data/importer/BackupManager.kt` | 导出/解析/导入备份 JSON |
| AI | `data/AIService.kt` | OpenAI 兼容接口：AI 解释、句子解析、真题解析、OCR 校正 |
| 工具 | `util/ResourceHost.kt`、`AudioCaches.kt`、`SpeechController.kt`、`NowPlaying.kt`、`ReminderService.kt`、`GrammarSpeech.kt`、`AutoBackup.kt` | R2 地址、音频缓存、TTS/音频播放、Media3 MediaSessionService 后台播放、每日提醒通知与角标 |
| 导航 | `ui/nav/AppNav.kt` | 全部路由（`Routes` 对象）；`BoxWithConstraints`，宽度 ≥600dp 且为平板时用左侧玻璃导航栏 `LeftGlassRail` |
| 主题/玻璃 | `ui/theme/Theme.kt`、`ui/components/Components.kt` | `AppPalette` / `AppType`；`MochiTheme`、`MochiBackdrop`、`GlassIconButton`、玻璃胶囊/表面 = 第 5 节改造重点 |
| 页面 | `ui/screens/` | `HomeScreen`、`StudyScreen`（词表/单词详情/学习设置）、`GrammarScreens`（语法列表/详情/测验/拼句）、`PracticeScreens`（测验/听写/拼词）、`ExamScreens`、`ExamDetailScreen`、`KanaScreen`、`SentenceAnalysisScreen`、`NoteScreens`、`SettingsScreens`、`StorageScreen`、`LearningDataScreen`、`DataSettingsScreen`、`PlanScreens`、`StatsScreen`、`SetupScreen`、`WordScreens` |
| 资产 | `assets/data/`、`assets/kana/` | 词库、语法、五十音笔顺 `kana_strokes.json`、音频等 |

R2 公共桶：`https://pub-1500481c387a49d59a8950657081f383.r2.dev`
- 试卷：`exams/<tag>/<examID>.json.gz` → 本地 `files/exam-papers/<examID>.json`
- 整套听力：`… → files/exam-audio/<examID>.mp3`；片段：`files/exam-clips/<examID>/`；配图：`files/exam-pictures/`

---

## 5. 液态玻璃：现状与改造方案（最高优先级）

### 5.1 现状（必须知道）

- 已引入 `io.github.feice11:mochi-compose:0.3.0`，并写了 `MochiTheme`、`rememberMochiBackdrop`、`MochiGlassCapsule`、`MochiGlassSurface`、`GlassIconButton`、`LeftGlassRail` 等调用。
- **但用户验收结论：液态玻璃效果实际没有加出来**（视觉上就是普通半透明/纯色，没有折射/模糊）。需要按下面方案重做，不要以为已经做了。
- `MIGRATION_NOTES.md` 第 4 节记录的"使用位置"只是 Mochi 壳的位置，不代表效果已生效，改造后要重写这一节并更新第 5 节降级差异。

### 5.2 推荐实现：AndroidLiquidGlassView

- 仓库：<https://github.com/QmDeve/AndroidLiquidGlassView>（MIT，作者 Donny Yang）
- 特性：iOS 26 风格液态玻璃，真实**折射 + 色散**；可调圆角、折射高度、折射偏移、色散、模糊半径、色调、触摸/弹性/拖拽
- 依赖（Maven Central）：`implementation("com.qmdeve.liquidglass:core:1.1.0")`（要求 Java 21+，minSdk 24+，本项目满足）
- 官方文档：仓库 `docs/guide/overview.md`、`docs/guide/component/AndroidLiquidGlassView.md`
- **关键限制：Android 13 以下（API < 33）该 View 只保持透明背景、不渲染任何效果**。本项目 minSdk 31，所以 API 31–32（Android 12/12L）必须自备降级方案。

核心用法（Java View 体系，Compose 里需 `AndroidView` 互操作）：

```java
// 1) 采样源：被玻璃盖住的内容容器（LiquidGlassView 需要 bind 一个 ViewGroup 作为采样源）
// 2) LiquidGlassView 叠在同一父布局上层
LiquidGlassView glass = findViewById(R.id.liquidGlassView);
glass.bind(contentContainer);          // bind(ViewGroup source)
glass.setCornerRadius(px);             // 0–99dp，默认 40dp
glass.setRefractionHeight(px);         // 12–50dp，默认 20dp
glass.setRefractionOffset(px);         // 20–120dp，默认 70dp
glass.setDispersion(0f..1f);           // 色散
glass.setBlurRadius(radius);
glass.setTintColorRed/Green/Blue/Alpha(...);
glass.setTouchEffectEnabled(true);     // 可选
```

### 5.3 接入建议（按"常驻元素"逐个做，别铺到列表项）

1. **先做最小验证**：新建一个 `ui/components/LiquidGlass.kt`，封装 `AndroidView(factory = { LiquidGlassView(ctx) })`，`onRelease/Dispose` 解绑；把采样源与玻璃层用 `Box` 叠放（内容在下、玻璃在上）。
   - ⚠️ 采样源必须是 `ViewGroup`，`AndroidView` 包裹的 Compose 内容需要拿到 `LocalView` 根或自建 `ComposeView`/`ViewGroup`；建议在 `MainActivity` 的 `setContent` 外层用一层 `FrameLayout` 承载，底栏/悬浮按钮的玻璃 `bind` 到这个根容器。
   - 或者：底栏用传统 View 容器承载（`AndroidView` 放整条导航栏），里面再放 Compose 按钮，减少互操作复杂度。
2. **改造对象（与 iOS 对齐）**：
   - 底部标签栏 / 平板左侧导航栏（`AppNav.kt`：`GlassBottomBar`、`LeftGlassRail`）
   - 悬浮/圆形图标按钮（`Components.kt`：`GlassIconButton`，听写播放控制、返回等）
   - 模态卡片、提示胶囊/Toast、首页 Hero 上的玻璃块
   - **不要**用于 `LazyColumn` 列表项/大滚动区域（Android 12 上 `RenderEffect` 过度绘制会卡，原始提示词明确禁止）
3. **Android 12（API 31–32）降级**：
   - 用 `Build.VERSION.SDK_INT >= 33` 判断：≥33 用 `LiquidGlassView`（`bind` 采样源 + 参数）；31–32 用 Compose 原生 `Modifier.blur(radius, BlurredEdgeTreatment.RoundedCorner)`（需 API 31+，满足）+ 半透明背景 + 1dp 高光描边做近似，或按提示词要求"Compose 原生 blur + 半透明"的降级实现；不要引入第二个玻璃库。
   - 在 `MIGRATION_NOTES.md` 第 5 节写清：API 33+ = 真实折射/色散；API 31–32 = blur + 半透明降级（无折射）。
4. **性能验证（未做）**：必须在 Android 12 与 Android 13+ 模拟器/真机各跑一次，看底栏滚动/切换时帧率、内存；列表项不挂玻璃。

### 5.4 依赖与冲突

- 两者可同时存在：`mochi-compose` 若最终不用可从 `gradle/libs.versions.toml` 与 `app/build.gradle.kts` 移除；若保留 Mochi 只用来做主题/背景也可以，但**玻璃效果以 AndroidLiquidGlassView 为准**。
- 提示词里的备选 `io.github.kyant0:backdrop` 未采用。

---

## 6. 已完成功能清单（代码层）

| 功能 | 关键实现 | 状态/备注 |
|---|---|---|
| JLPT 分级词库、艾宾浩斯复习计划 | `AppStore` + Room `PlanDao` | 已实现，未真机验收 |
| 记单词 / 记语法 / 学习流程 | `StudyScreen`、`GrammarScreens` | 含 300dp 平板侧栏双栏（宽 ≥600dp） |
| 单词测验、听写、拼词 | `PracticeScreens.kt` | 听写含 随机/播放列表/重播/自动下一个/循环/中文释义/单语显示 |
| 语法测验、拼句 | `GrammarScreens.kt` | 标题已对齐"拼句模式" |
| 真题在线作答 | `ExamScreens.kt`、`ExamDetailScreen.kt` | 练习/考试模式、倒计时、答题卡、交卷判分、错题归集、AI 解析、听力片段；**未实测** |
| 五十音表 + 笔顺 | `KanaScreen.kt`、`assets/data/kana_strokes.json` | 平/片假名、清音/浊音/拗音、笔顺动画；**未实测** |
| 句子结构解析（AI） | `SentenceAnalysisScreen.kt`、`AIService.analyzeSentence` | 需用户配置 AI Key |
| 笔记 + 手写 + OCR | `NoteScreens.kt` | 多页画布、缩放、ML Kit Digital Ink 日文 OCR、识别校正弹窗、PDF 导出（SAF）、按范围筛选、手写 OCR 文本搜索 |
| 每日提醒 + 桌面角标 | `ReminderService.kt` | 角标为通知 `setNumber/setShowBadge` 近似 |
| 发音体系 | `SpeechController.kt`、`NowPlaying.kt`、`AudioCaches.kt` | NHK 音频 + 系统 TTS + 例句缓存 + Media3 MediaSessionService 后台/锁屏播放；**未实测** |
| 本地备份 | `BackupManager.kt`、`AutoBackup.kt`、`DataSettingsScreen.kt` | SAF 导出/导入 JSON + 每日自动备份；iCloud/WebDAV/局域网同步按需求不做 |
| 存储空间管理 | `StorageScreen.kt`、`ExamPaperLoader.kt` | 预下载/取消/删除缓存 |
| 学习数据清理 | `LearningDataScreen.kt` | 8 类清除 |
| 平板适配 | `AppNav.kt`（左侧导航）、三主列表页侧栏 | 其余二级页未逐一适配 |
| 设置/关于/发音设置 | `SettingsScreens.kt` | 关于页已按 iOS `AboutView` 重写；其他页文案部分走查 |

---

## 7. 未完成 / 未验证 / 已知差距

1. **液态玻璃未生效**（见第 5 节）——最高优先级。
2. **没有任何真机/模拟器测试**；下列高风险路径需要重点回归：真题下载与作答、五十音笔顺、手写画布多页/缩放/OCR/PDF、Media3 后台播放与通知、每日提醒/角标、SAF 导入导出、平板横竖屏切换。
3. **Release 签名 APK 未出包**；签名文件在本地不入库。
4. **跨配置状态保留**：多处仍用 `remember { mutableStateOf }`，提示词要求"必须保留的状态用 `rememberSaveable`"，未逐页核查（笔记编辑器手写/页码、部分筛选条件可能旋转丢失）。
5. **逐屏视觉核对**：padding/字阶/色彩/圆角未逐 SwiftUI 文件核对；部分二级页文案未逐字对照（听写/拼词/拼句/关于/设置已做）。
6. **`MIGRATION_NOTES.md` 对照表不全**：59 个 Swift 视图只覆盖约 34 个。
7. **平台差异近似项**：桌面角标（通知 number 近似，部分桌面不显示）、手写 OCR（ML Kit Digital Ink 替代 iOS Ductus）、无在线同步。
8. **可能残留的自造小字**：需要再扫一遍 `ui/screens/*.kt` 里 `Text("` 的说明性小字，只保留 Swift 原文或平台差异说明。

---

## 8. 用户约束（必须遵守）

- 严格 1:1 复刻 iOS 的功能与界面布局；**不添加 iOS 端不存在的功能**。
- 文案只用 Swift 项目原文，**平台差异除外**；不要再造解释性小字。
- 不接受"打折扣"的实现；忽略工程量。
- Android 平板适配必须做（左侧导航 + 主列表页 300dp 侧栏）。
- 有平台差异先查 Android 可行性再定方案。
- 打包过久可放弃，用户自己出包。

---

## 9. 提交记录（关键里程碑）

`4afe29a` 第一版 → `f7a69b9` release 签名 → `b59a00c` 真题在线作答 → `c52d654` 五十音 → `0881290` 存储/学习数据/设置 → `05cb43e` 备份+发音 → `e17e598` 笔记+OCR → `a1ba966` 平板左侧玻璃导航+文案 → `0a078b9` 收藏本/笔记筛选 → `3df07f7` 词表侧栏 → `7b03d26` 语法侧栏 → `2f9d11b` 真题首页侧栏 → `5d2f313` 手写多页/缩放/校正/PDF → `14df03a` 笔记本分类+手写搜索 → `97f8d27` 关于页重写 → `b024e80`/`bd6fec8`/`38bff38` 听写/拼句/单语显示。

---

## 10. 接手后建议顺序

1. 本地先 `./gradlew :app:assembleDebug` 装真机跑一遍，列问题清单。
2. 按第 5 节接入 `AndroidLiquidGlassView` 并做 API 31–32 的 blur 降级；在 Android 12 与 13+ 各验证一次性能。
3. 补 `rememberSaveable` 审查、逐屏视觉/文案核对、补全 `MIGRATION_NOTES.md` 文件对照表，同步更新玻璃章节。
4. 真机回归第 7 节第 2 条列出的高风险路径，修复后出 release 签名包。

---

## 11. 2026-12-28 第二轮更新（真机截图核对 + 液态玻璃）

- 液态玻璃已落地：`com.qmdeve.liquidglass:core:1.0.3`（1.1.0 需 compileSdk 37，本地只有 36，API 相同）；`GlassBackdrop` 通过 overlay 层 + `bind(ComposeView)` 实现，折射参数经反射调为 12dp/8dp 避免前景文字重影；`GlassIconButton`/`GlassCapsule`/底部标签栏/跳过/真题/完成 均已生效。
- 手机端主流程按 iOS 对齐并通过真机截图核对：Setup、Home、单词/语法（新建计划选择页 + 计划设置）、真题首页、设置首页（详见 MIGRATION_NOTES 第 11 节）。
- 已完成二级页核对：学习统计、五十音表、全局搜索、真题成绩、句法解析（MIGRATION_NOTES 第 12 节）。已核对设置子页：单词/语法设置、在线词典、发音、存储空间、学习数据、备份与重置、关于（MIGRATION_NOTES 第 14/15 节）。待办：生词本/语法本/错题本/收藏本/笔记本列表与编辑器、单词/语法详情、听写/拼词/拼句、真题概览与作答；Android 12 降级路径实测；平板布局核对；`compare/` 对比图与 `shots/` 截图在工作区（未入库）。
