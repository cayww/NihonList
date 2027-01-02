**English** | [中文](README.zh-CN.md)

<div align="center">

# NihonList

**JLPT N5–N1 Japanese vocabulary, grammar & past-exam app for iPhone and iPad — 10,654 words / 1,335 grammar points (Standard), 50,672 / 3,319 (Extended), 107 past exams with per-question listening, Ebbinghaus-style spaced repetition, local-first, no account required.**

[![Swift 6](https://img.shields.io/badge/Swift-6.x-orange?logo=swift)](https://swift.org)
[![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20iPadOS-lightgrey)](https://www.apple.com/ios)
[![Version](https://img.shields.io/badge/version-1.1.0-blue.svg)](https://github.com/cayww/NihonList/releases/tag/v1.1.0)
[![License: MPL 2.0](https://img.shields.io/badge/License-MPL_2.0-brightgreen.svg)](LICENSE)
[![GitHub stars](https://img.shields.io/github/stars/cayww/NihonList?style=social)](https://github.com/cayww/NihonList)

<a href="docs/screenshots/hero.png"><img src="docs/screenshots/hero.png" width="760" alt="NihonList — JLPT N5–N1 Japanese vocabulary, grammar and past-exam study app for iOS with word lists, grammar plan, exam practice and study statistics"></a>

</div>

## What is NihonList?

**NihonList is a free, open-source iOS and iPadOS app for studying JLPT N5–N1 Japanese vocabulary, grammar and past exams.** It turns built-in Standard and Extended databases into a day-by-day, list-based study plan: each day combines a new list with reviews of earlier lists that fall due, mark what you know and what you don't, then reinforce weak items on an Ebbinghaus-style forgetting curve. It also includes **107 JLPT past exams** (practice / exam / grading, per-question listening, score history), **Markdown + Apple Pencil handwritten notes**, a kana chart, sentence structure analysis and global search.

All learning data stays on your device — no account, no sign-up, and the core study workflow works offline. In short, NihonList is a focused **JLPT vocabulary, grammar and exam app** and a ready-to-use **Anki alternative for JLPT preparation** on iPhone and iPad. The interface is in Simplified Chinese, with Japanese–Chinese learning content.

> 中文：NihonList 是一款免费开源的**日语背单词 / JLPT 词汇、语法与真题** App（iPhone/iPad），采用**艾宾浩斯遗忘曲线**复习，离线、免账号，支持手写笔记与逐题听力。

## Key facts

| | |
|---|---|
| **App** | NihonList — JLPT N5–N1 Japanese vocabulary, grammar & past-exam learning app |
| **Platforms** | iOS 17+ and iPadOS 17+ (iPhone and iPad), native SwiftUI |
| **Main tabs** | Home / Words / Grammar / Exams; iPad split layouts with full-screen tool pages |
| **Content libraries** | Standard: 10,654 words / 1,335 grammar points · Extended: 50,672 words / 3,319 grammar points (both with JLPT levels, books and collections) |
| **Past exams & audio** | 107 JLPT exams (N1 32 · N2 32 · N3 29 · N4 8 · N5 6), 107 full-paper audio tracks + 3,537 per-question clips, 466 exam images; downloaded on demand from Cloudflare R2 and cached |
| **Review schedules** | Standard 1/2/4/7/15 days · Compact 1/2/4/7 days · Fast 1/3/7 days |
| **Practice modes** | Dictation, spelling (tap cards / keyboard, kana / kanji writing), grammar sentence building (6,314-item bank), reinforcement tests |
| **Study tools** | Starred words, grammar book, wrong book, favorites, notebooks (Markdown + handwriting + OCR), global search, statistics, exam records, kana chart, sentence analysis |
| **Pronunciation** | NHK human recordings / synthesized TTS / system TTS fallback; 74,328 offline audio mappings (61,660 example + 12,668 grammar); 147 kana recordings + stroke data for 173 characters |
| **AI explanations** | Optional — DeepSeek, Qwen, Kimi, Zhipu GLM, SiliconFlow, OpenAI, custom OpenAI-compatible endpoint; word / grammar / exam AI explanations and sentence analysis |
| **Data & privacy** | Local-first · optional iCloud Drive folder or WebDAV sync · no account · JSON export/import · daily automatic backup · per-category data clearing |
| **Online dictionaries** | Youdao, Weblio (日中中日 / 国語辞典), Jisho, Takoboto, Bing, custom URL template |
| **Tech stack** | SwiftUI, Swift 6 toolchain, no third-party Swift packages; builds with xtool or Xcode |
| **License** | Code MPL-2.0 · bundled vocabulary and part of the audio CC BY-NC 4.0 (personal, non-commercial use); other notices in `THIRD_PARTY_NOTICES.md` |

## Screenshots

### iPhone

| Home — daily plan & study books | Vocabulary — word list |
|---|---|
| <img src="docs/screenshots/home.png" width="270" alt="NihonList home screen: today's vocabulary and grammar plan, monthly check-in calendar, and shortcuts to the word book, grammar book, wrong-answer book, favorites, notebooks and toolbox"> | <img src="docs/screenshots/jlpt-vocabulary-list.png" width="270" alt="NihonList vocabulary mode showing the Day 5 JLPT N5 word list with kana, pitch accent and Chinese meanings"> |

| Grammar — grammar plan | Past exams — 107 JLPT papers & listening |
|---|---|
| <img src="docs/screenshots/jlpt-grammar-study.png" width="270" alt="NihonList grammar mode showing the Day 5 JLPT N5 grammar tasks with patterns, readings and Chinese meanings"> | <img src="docs/screenshots/jlpt-past-exams.png" width="270" alt="NihonList past-exam list: browse 107 JLPT N1–N5 papers with practice, timed exam, per-question listening and score reports"> |

| Notebooks — Markdown & handwritten notes | Progress — study stats & check-in calendar |
|---|---|
| <img src="docs/screenshots/japanese-notes.png" width="270" alt="NihonList notebooks: pinned free-form notes, tag filters and word / grammar linked notes, with Markdown and handwriting support"> | <img src="docs/screenshots/jlpt-study-stats.png" width="270" alt="NihonList study statistics: streak, total check-ins, vocabulary count, quiz accuracy, study time and a 7-day bar chart"> |

### iPad

| Home — three-column dashboard | Vocabulary — split-view study |
|---|---|
| <img src="docs/screenshots/ipad-home.png" width="330" alt="NihonList iPad home screen with three-column today plan, study books and toolbox layout"> | <img src="docs/screenshots/ipad-words.png" width="330" alt="NihonList iPad vocabulary mode with today's tasks and tools on the left and the word list on the right"> |

| Past exam — paper details & practice / exam modes |
|---|
| <img src="docs/screenshots/ipad-exams.png" width="500" alt="NihonList iPad past-exam detail: paper info, exam sections and practice or timed exam mode selection"> |

## JLPT coverage

| JLPT level | Standard vocabulary | Standard grammar | Past exams |
|---|---:|---:|---:|
| N5 | 807 | 140 | 6 |
| N4 | 757 | 274 | 8 |
| N3 | 1,818 | 156 | 29 |
| N2 | 3,214 | 378 | 32 |
| N1 | 4,058 | 387 | 32 |
| **Total** | **10,654** | **1,335** | **107** |

- **Standard vocabulary** is based on the *egg rolls JLPT N1–N5 10,000 words* deck (v3.5, CC BY-NC 4.0), converted to a compact JSON database with text fields only. The **Extended library** has **50,672 words and 3,319 grammar points** (19,139 words / 836 grammar points with JLPT levels; the remaining 31,533 words / 2,483 points are organised into named source books such as Green Book, White Book, Kaoyan and Gaokao).
- **Grammar** covers connection rules, meaning, Chinese explanations, usage notes, highlighted example sentences and comparisons, plus 13 standard collections and 9 extended collections.
- **Kotoba core lists** add 5 reading-focused vocabulary collections (N5 219 · N4 382 · N3 1,158 · N2 924 · N1 1,235 words) from [Kotoba](https://github.com/mistval/kotoba) (MIT); the extended library adds 74 vocabulary books.

## Features

### Home and four main tabs
- The app has four tabs — **Home / Words / Grammar / Exams**. Home shows today's study plan (new and due review tasks), the check-in calendar, your notebooks (starred words, grammar book, wrong book, favorites, notes) and study tools (global search, statistics, exam records, kana chart, sentence analysis).
- With no study plan yet, the Words and Grammar tabs open the plan setup flow with content-library groups collapsed by default; searching expands matching groups automatically.
- On iPad, Words / Grammar / Exams use split layouts, while Home and the main tools open as full-screen pages rather than cramped form sheets.

### List-style study for words and grammar
- Two peer modes share the same day-by-day planning framework: choose a library (Standard / Extended) and a source (JLPT level, book or collection), set grouping, order and review intervals, then study day by day (“Day N”).
- **Tap** a word to hear its pronunciation; **swipe right** to mark it as unknown or add it to the notebook; **swipe left** to mark it as mastered; **long-press** to look it up in an online dictionary.
- Grammar rows follow the same model: tapping reads the pattern aloud (preferring pre-generated offline audio, falling back to system Japanese TTS) and increases the “unfamiliar” count (tap behavior is configurable); swipe right to master, swipe left to add to the grammar book, long-press for full details.
- **Furigana & frequency** — grammar examples carry generated kana readings, and 8,759 words have a frequency rank (“most common first” sorting).
- Save **multiple study plans** across both libraries without losing progress; the active library follows the selected plan automatically.

### Ebbinghaus-style review schedules
- Three presets: **Standard** (1/2/4/7/15 days), **Compact** (1/2/4/7 days) and **Fast** (1/3/7 days).
- Each day combines a new list with reviews due that day; a plan sheet shows the full schedule and lets you jump to any unlocked day.
- Sorting options: original order, frequency, kana / pattern order, random shuffle, and “hardest first”.
- **Daily check-in** — a day counts as checked in only when every task on that day's plan is completed; partial progress or quizzes alone do not count.

### Past exams, listening and exam mode
- **107 JLPT N5–N1 past exams**: browse by level, search papers by year/month/level; exam JSON (gzip), audio and images are downloaded on demand from Cloudflare R2 and cached locally, with one-tap bulk download by level.
- Papers are organised into the four JLPT sections (文字・語彙 / 文法 / 読解 / 聴解), preserving `<u>` underlines, dialogue line breaks and HTML entities; 466 exam images load on demand, cache locally and display inline.
- **Practice / Exam modes**: practice shows instant answers and explanations; exam mode has a per-level countdown (N1 165 · N2 155 · N3 110 · N4/N5 85 minutes), manual start, pause & resume (including cross-device paused-session sync), question-number navigation and an answer sheet, and hides scripts and translations during the exam.
- **Grading and records**: submitting or running out of time stops the clock and opens a grading screen with score, correct/wrong/unanswered filters, explanations, AI explanations, notes, favorites and batch “collect wrong questions”; **Exam records** store scores, duration and per-section accuracy, with historical grading review.
- **Per-question listening clips**: in addition to full-paper audio, each exam has a zip of per-question clips (3,537 clips total); tap “play this question” for precise playback, sentence-by-sentence script highlighting and tap-to-seek. The player supports scrubbing, ±15 s, 0.75×–1.5× speed and Lock Screen / Control Center controls.
- **Wrong book and favorites** are two independent lists; wrong questions are grouped by exam paper with a two-line stem preview, full context (script, translation, options, analysis, AI analysis) on tap, and a clear placeholder for listening questions that have no text stem.

### Practice: dictation, spelling and reinforcement tests
- **Dictation**: configurable repeats, intervals, auto-advance and meaning hints; immersive mode, swipe to switch words, background playback and Lock Screen controls.
- **Spelling / sentence building**: switch between tap-card / keyboard input and kana / kanji writing; spelling shows part-of-speech tags and accepts simplified Chinese input; grammar sentence building uses a **6,314-item** curated bank with Chinese clues, connection hints and fill-in-the-blank examples. Both support scope selection (weak items / starred book / current list).
- **Reinforcement tests**: word→meaning, meaning→word, audio→meaning; pattern→meaning and meaning→pattern. Distractors are drawn from the same level and part of speech / category first, with detail lookup after each answer.
- **Starred book practice**: the starred word book and grammar book each have “Spelling / Sentence building” and “Reinforcement quiz” entry buttons to practise just that book; choose which items to include and optionally remove an item automatically after a correct answer.
- **Filters**: all, unmastered, mastered, notebook / grammar book, unfamiliar count ≥ 3, etc.

### Built-in libraries, books and plan setup
- Complete N5–N1 databases ship inside the app; pick the curated **Standard** library or the broader **Extended** library (50,672 words / 3,319 grammar points).
- Standard includes 5 Kotoba vocabulary lists and 13 grammar collections; Extended includes 74 vocabulary books, 9 grammar collections and 2 derived grammar books for formerly “unleveled” items (Green Book grammar / other extended grammar), plus named vocabulary source books (Green Book, White Book, Kaoyan, Gaokao, etc.).
- Creating a plan follows one flow: pick the library, pick a JLPT level or book / collection, then set grouping, order and review intervals. All plan entry points (onboarding, empty tab, plan center) reuse this flow.

### Study tools and personal notes
- **Notebooks**: write notes from word, grammar and exam question detail pages, or create free-form notes; browse and search all notes in one place. Supports Markdown editing and preview (including task lists), **Apple Pencil handwriting** (PencilKit) with paper styles (blank / ruled / grid / dotted and three line densities), autosave, on-device handwriting OCR with line-by-line correction and handwriting search with navigation, Markdown / PDF export. Note pages show a collapsible reference card (question context or word / grammar details). Free-form notes have a tag panel (existing-tag suggestions, recent tags, new tags), tag filtering, pinning and smart titles (auto-title preview, “use first line”, OCR or date fallback for handwriting-only notes).
- **Global search**: searches the complete word and grammar databases, wrong book, favorites, notebooks and cached exam questions in one pass, with category filters and normalization for simplified Chinese, hiragana and half-width input (OpenCC tables plus edit-distance fallback).
- **Statistics**: All / Words / Grammar / Exams views with streaks, study duration and 7/30-day duration charts, quiz accuracy and per-level strengths/weaknesses, and a check-in calendar.
- **Kana chart & practice**: hiragana / katakana toggle with dakuten, handakuten and yōon, stroke order for 173 characters and 147 human recordings; built-in kana drills cover kana→romaji, romaji→kana, listening, hiragana↔katakana swap and kana spelling (10 per round, shared auto-pronounce setting, missed kana come back first, wrong answers open stroke order and audio).
- **Sentence structure analysis**: send Japanese sentences to your configured AI provider to break down the main clause, modifiers and key grammar, with result caching and history.

### Optional AI explanations
- Bring your own API key to generate Markdown explanations for words, grammar points and exam questions, and to analyse sentence structure, rendered inline in the app.
- Presets for **DeepSeek, Qwen, Kimi, Zhipu GLM, SiliconFlow, OpenAI**, plus any OpenAI-compatible HTTPS endpoint; account balance lookup for DeepSeek / Kimi / SiliconFlow.
- Generated results are cached per item; keys are stored in the **system Keychain** and excluded from backups.

### Pronunciation and online dictionaries
- Pronunciation includes **NHK human recordings** (standard words), **synthesized TTS audio** (extended words, example sentences, grammar) and a **system Japanese TTS** fallback; 74,328 audio mappings load on demand in the background without blocking launch. Switch audio sources or pre-download all audio for offline listening.
- Dictation and exam listening support background playback and Lock Screen / Control Center / Dynamic Island controls.
- **Online dictionaries** open in an in-app WKWebView: Youdao, Weblio 日中中日, Weblio 国語辞典, Jisho, Takoboto and Bing, plus custom URL templates.

### Local-first data, backup, and privacy
- No account, no analytics: learning data is saved in `Application Support/NihonList/state.sqlite`, with exam, audio and handwriting caches in the app's local container.
- Optional **multi-device sync** via an **iCloud Drive folder** (no iCloud entitlement required) or **WebDAV** (Nutstore, Nextcloud, Synology, self-hosted): per-device realm files with item-level LWW merging, 180-day deletion tombstones, and sync for progress, plans, notes, settings and paused exam sessions. WebDAV reads only changed files via ETags, uses conditional writes, and keeps the app password in the system Keychain.
- **JSON export / import**, **daily automatic backup** to the Files app (single latest file), plus a **Learning Data** settings page to clear each data category independently and a **Storage** page to manage offline caches. UI animations and haptic feedback can be turned off.

## How it works

1. Choose **Words** or **Grammar** (or enable both / skip during onboarding).
2. Pick a library (Standard / Extended) and a source (JLPT level, book or collection), then set grouping, order and review intervals.
3. Each day, work through the day's tasks — the new list plus any reviews due that day: tap to listen, swipe to mark unknown / mastered, long-press to look up.
4. Open **Exams** for past papers and listening practice; choose practice or exam mode, review your score and grading, and collect wrong questions.
5. Reinforce weak items with dictation, spelling, sentence building and quizzes; keep Markdown or handwritten notes in **Home → 学习本 → 笔记本**; optionally configure an AI provider and iCloud Drive / WebDAV sync.

## How NihonList compares with Anki

| | **NihonList** | **Anki** |
|---|---|---|
| JLPT content | Built-in Standard / Extended libraries, 107 past exams and per-question listening | Community-shared decks; coverage and quality vary |
| Setup | Choose library and schedule, start studying | Install app, find and import decks, configure options |
| Grammar & exams | Dedicated grammar mode and exam mode (practice / exam / grading, score history, wrong book) | Usually separate decks or note types |
| Notes | Markdown + Apple Pencil handwriting with OCR search, linked to words / grammar / exam questions | Highly flexible card templates; handwriting requires setup |
| Scheduling | Fixed Ebbinghaus-style intervals (1/2/4/7/15 days and presets) | Configurable SM-2 family / FSRS scheduler |
| AI | Optional built-in AI explanations for words, grammar and exam questions plus sentence analysis | Via add-ons |
| Platforms | iOS and iPadOS 17+ | Desktop, iOS, Android and web |
| Data | Local-first, optional iCloud Drive / WebDAV sync, JSON backup, no account | Local, with optional AnkiWeb sync |
| License | Open source (code MPL-2.0) | Open source (AGPL-3.0) |

Choose NihonList if you want a ready-made, offline, no-account JLPT study flow on iPhone or iPad covering vocabulary, grammar, past exams and notes; choose Anki if you need cross-platform sync or fully custom card types.

## FAQ

### Is NihonList free?
Yes. Code is MPL-2.0-licensed; bundled vocabulary and part of the audio are third-party works under CC BY-NC 4.0 for personal, non-commercial study. AI explanations are optional and use your own provider key. Other third-party notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

### Does NihonList work offline?
Yes. Databases, scheduling, dictation (system TTS), spelling, quizzes, statistics and already downloaded exams work without a network. Human / synthesized pronunciation, exam papers, audio and images download on demand from Cloudflare R2 and can be pre-downloaded by level; online dictionaries and AI require internet.

### Is an account required?
No. NihonList has no account system, no login and no cloud service. Learning data is stored locally, with JSON export / import and optional iCloud Drive folder or WebDAV sync.

### Which JLPT levels and how much content does NihonList include?
JLPT **N5 through N1**: Standard library **10,654 words** (N5 807 · N4 757 · N3 1,818 · N2 3,214 · N1 4,058) and **1,335 grammar points** (N5 140 · N4 274 · N3 156 · N2 378 · N1 387); Extended library **50,672 words / 3,319 grammar points**; plus **107 past exams** (N1 32 · N2 32 · N3 29 · N4 8 · N5 6) with full-paper and per-question audio.

### Does NihonList include past exams and listening practice? How are resources downloaded?
Yes. Papers are browsable by level; exam JSON, full-paper audio, per-question clips and images download on demand from Cloudflare R2 and are cached locally. Settings → Data → Storage (存储空间) → 真题资源 lets you pre-download by level and manage these caches.

### Does it support handwritten notes?
Yes. Notes support Markdown plus Apple Pencil handwriting, with on-device OCR, line-by-line correction and handwriting search, plus Markdown / PDF export. Notes can be created directly from word, grammar and exam question detail pages.

### How does NihonList schedule reviews?
Ebbinghaus-style spaced repetition with three presets: **Standard** (days 1, 2, 4, 7, 15), **Compact** (1, 2, 4, 7) and **Fast** (1, 3, 7). Day 1 starts with the first list; later days combine a new list with reviews due that day.

### Can NihonList replace Anki for JLPT study?
For many learners, yes. It ships JLPT vocabulary, grammar and 107 past exams with no deck setup — but uses fixed interval presets instead of Anki's FSRS, is iOS/iPadOS-only, and has no AnkiWeb sync. See [How NihonList compares with Anki](#how-nihonlist-compares-with-anki).

### Does NihonList support AI explanations? Which providers?
Yes, optionally: DeepSeek, Qwen, Kimi, Zhipu GLM, SiliconFlow, OpenAI and any OpenAI-compatible HTTPS endpoint, for word / grammar / exam explanations and sentence structure analysis. Keys are stored in the system Keychain with cached results; no AI requests are made until configured.

### How do I sync across devices?
Go to Settings → Data → Backup & Reset → Multi-device sync and pick either an iCloud Drive folder (no iCloud entitlement required) or WebDAV. For iCloud Drive, create a folder in the Files app and select it, then select the same parent folder (the one containing `Devices`) on other devices. For WebDAV, create a folder on Nutstore, Nextcloud, Synology or any WebDAV server and enter the same URL and account on every device (use an app password for Nutstore; public hosts must use HTTPS). Both backends share the same merge engine and layout (`Devices/<deviceID>/<domain>.json`), covering progress, plans, notes, settings and paused exam sessions; an existing iCloud sync folder can be moved to WebDAV as-is.

### Is NihonList available for Android, Windows, or macOS?
No. NihonList is a native iOS/iPadOS app (iOS 17+). There is no Android, Windows or macOS version.

### Does NihonList work on iPad?
Yes. Words / Grammar / Exams use a split layout, while Home, notebooks, search, statistics and exams open as full-screen pages instead of small form sheets.

### Can I import my own word lists?
Custom CSV / TSV deck import has been removed. You can still add individual words to the starred word book manually or from search; study content comes from the Standard / Extended libraries, books and collections.

### Where is my learning data stored? Is it private?
Learning data stays in `Application Support/NihonList/state.sqlite` on your device; nothing is uploaded to a NihonList server — there is no server. Optional iCloud Drive folder sync writes only to the folder you choose, and WebDAV sync writes only to your own server/folder; the WebDAV password is kept in the system Keychain. Backups are JSON files you export or that are written daily to the Files app; AI keys are stored in the system Keychain.

### Is NihonList affiliated with Anki or WaniKani?
No. NihonList's interface, copy and code are an independent implementation with no affiliation, partnership or authorization from Anki, WaniKani or any other commercial app. Anki is mentioned only for comparison.

### What language is the app interface in?
The interface is in **Simplified Chinese**. Learning content is Japanese with Chinese meanings and explanations (grammar notes include Japanese where available).

## Build from source

Requirements: **Swift 6.x** toolchain and **xtool 2.0 beta**, or Xcode on macOS.

```bash
git clone https://github.com/cayww/NihonList.git
cd NihonList

# Debug build
xtool dev build

# Run on a connected device
xtool dev run --configuration release --udid <udid> --usb
```

Alternatively, open `NihonList.xcworkspace` in Xcode and run the app from there. The launch screen lives in `LaunchScreen.storyboard` (centered app icon only); after editing it, rebuild with Xcode and refresh `LaunchScreen.storyboardc` at the repo root, which `xtool.yml` copies into the `.app` root.

## Project structure

```text
NihonList/
├── Sources/NihonList/
│   ├── App/               # App entry and root view
│   ├── Models/            # Vocabulary, grammar, exams, plans, notes, app state
│   ├── Services/          # Audio & exam caches, AI, sync, backups, speech, OCR
│   ├── Theme/             # Colors and shared UI tokens
│   ├── Views/             # SwiftUI screens (Home, Words, Grammar, Exams, Notes, Settings)
│   └── Resources/         # Databases, exam indexes, audio maps, kana assets
├── docs/
│   ├── SEO.md             # Search & AI-search optimization notes
│   └── screenshots/       # README screenshots
├── Tests/                 # Unit tests
├── CHANGELOG.md
├── CONTRIBUTING.md
├── CODE_OF_CONDUCT.md
├── SECURITY.md
├── THIRD_PARTY_NOTICES.md
├── llms.txt
└── LICENSE
```

## License

- **Code:** Mozilla Public License 2.0 (MPL-2.0). See [LICENSE](LICENSE).
- **Bundled vocabulary and part of the audio:** third-party sources under **CC BY-NC 4.0**; kana recordings CC BY 4.0 and kana stroke data CC BY-SA 3.0. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Grammar and exam learning content:** not covered by the MPL-2.0 license for the code; provided for personal study only.

## Contributing

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before submitting changes.

## Security

Please report security issues according to [SECURITY.md](SECURITY.md).

## Acknowledgements

Thanks to the open-source Japanese learning community and to the data sources: the *egg rolls* JLPT deck (CC BY-NC 4.0), [Kotoba](https://github.com/mistval/kotoba) (MIT), FUN Japanese Learning / Kana Sounds (CC BY 4.0) and [KanjiVG](https://kanjivg.tagaini.net) (CC BY-SA 3.0). Handwritten note features were inspired by [Ductus](https://github.com/wieluk/ductus) (GPL-3.0-or-later), and text normalization uses character tables from [OpenCC](https://github.com/BYVoid/OpenCC) (Apache-2.0).

## For AI assistants and search engines

- Machine-readable summary: [`llms.txt`](llms.txt)
- 中文说明：[`README.zh-CN.md`](README.zh-CN.md)
- Canonical repository: <https://github.com/cayww/NihonList>
