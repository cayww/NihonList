# 第三方内容与开源声明

本仓库的 **源代码** 以 MIT 许可发布（见 `LICENSE`）。以下第三方内容与开源项目各有其许可，不适用 MIT 许可，且仅用于个人学习、非商业用途。

## 1. JLPT 词库数据

- 作品：《【egg rolls】JLPT N1～N5 一万词》Anki 牌组 v3.5
- 作者：egg rolls（<https://github.com/5mdld/anki-jlpt-decks>）
- 许可：Creative Commons Attribution-NonCommercial 4.0 International（CC BY-NC 4.0）
  <https://creativecommons.org/licenses/by-nc/4.0/>
- 本仓库中的位置：`Sources/NihonList/Resources/vocab.json`
- 修改说明：从牌组中提取文本字段（单词、假名、音调、词性、中文释义、补充说明、例句/关联词、标签）并转换为紧凑 JSON；未包含音频文件与牌组中的其他媒体。示例数据与释义归原作者所有。
- 使用限制：仅限个人学习、研究等非商业用途；再分发时须保留署名与本说明。如需商业使用，请自行联系原作者获取授权。

## 2. 词汇精选合集数据

- 来源：[Kotoba](https://github.com/mistval/kotoba) 开源日语学习 Discord Bot 的 JLPT N5–N1 阅读题库（`resources/quiz_data/*.json`）。
- 许可：MIT License（Copyright (c) 2018 mistval）。
- 本仓库中的位置：`Sources/NihonList/Resources/vocab_collections.json`
- 修改说明：仅将 Kotoba 词条按词面 / 读音匹配到本地词库的条目 id，生成「Kotoba N5–N1 核心词」合集；单词释义、例句与音频仍来自 `vocab.json` 对应来源，不包含 Kotoba 的英文释义。

## 3. 真人发音音频

- 来源：上述 egg rolls 牌组 `VocabAudio` 字段中的 NHK 播音员录音（CC BY-NC 4.0）。
- 存放位置：独立仓库 <https://gitee.com/ireinasuki/listjp-audio>（Gitee 音频仓库沿用原仓库名；不随 App 安装包分发，App 按需下载）。
- 文件命名：`<note_id>.mp3`，与 `vocab.json` 中的 `id` 对应。
- 使用限制：仅限个人学习、非商业用途；版权归原作者及录音权利人所有。

## 4. 五十音真人发音音频（Kana Sounds）

- 来源：Kana Sounds 数据集 <https://huggingface.co/datasets/arsalan-anwari/kana-sounds>（整理者 Arsalan Anwari，即 Kana Trainer 作者 <https://github.com/arsalan-anwari/kana-trainer>），录音出自 FUN Japanese Learning 片假名课程 <https://funjapaneselearning.com>。
- 许可：Creative Commons Attribution 4.0 International（CC BY 4.0）
  <https://creativecommons.org/licenses/by/4.0/>
- 本仓库中的位置：`Sources/NihonList/Resources/kana-*.mp3`（五十音表用 104 条：清音 46、浊音 20、半浊音 5、拗音 33）与 `Sources/NihonList/Resources/kana-tokushon-*.mp3`（片假名外来音 43 条）。
- 修改说明：仅重命名文件（与 App 的罗马音拼写对应；ぢ / づ 与 しゃ / ちゃ / じゃ 行沿用原录音文件名 di / du / sya / cya / zya），音频内容未改动；使用时不作音高与响度调整。App 在关于页署名「五十音真人发音：FUN Japanese Learning（CC BY 4.0）」。

## 5. 参考与致谢

- 学习流程与产品思路参考了 List背单词。
- 本项目的界面、文案与代码为独立实现，与 List背单词及其他商业背单词应用无任何关联、合作或授权关系。
- 列表式词单记忆与 1/2/4/7/15 天复习节奏属于通用的学习方法。

## 6. 其他开源引用

- [Contributor Covenant 2.1](https://www.contributor-covenant.org/version/2/1/code_of_conduct/)：`CODE_OF_CONDUCT.md` 采用的行为准则模板。

## 7. 假名笔顺数据（KanjiVG）

- 来源：[KanjiVG](https://kanjivg.tagaini.net)（Copyright (C) 2009/2010/2011 Ulrich Apel）。
- 许可：Creative Commons Attribution-ShareAlike 3.0 International（CC BY-SA 3.0）
  <https://creativecommons.org/licenses/by-sa/3.0/>
- 本仓库中的位置：`Sources/NihonList/Resources/kana_strokes.json`（平假名、片假名及长音符共 173 个字符）。
- 修改说明：仅提取原始 SVG 中各笔画的路径数据并整理为 JSON，路径内容未改动；App 在「关于 → 开源内容」署名「假名笔顺：KanjiVG（CC BY-SA 3.0）」。

## 8. 手写笔记（Ductus）

- 来源：[Ductus](https://github.com/wieluk/ductus)（作者 wieluk），跨平台手写笔记应用。
- 许可：GNU General Public License v3.0 or later（GPL-3.0-or-later）
  <https://www.gnu.org/licenses/gpl-3.0.html>
- 使用范围：App 随记 / 手写笔记功能的设计与交互参考了 Ductus 的笔记组织、手写与页面管理思路。
- App 在「关于 → 开源内容」署名「手写笔记：Ductus（GPL-3.0-or-later）」。

## 9. 繁简与日文新字体映射（OpenCC）

- 来源：[OpenCC](https://github.com/BYVoid/OpenCC) 的 `TSPhrases` / `TSCharacters` / `JPShinjitaiCharacters` 词表。
- 许可：Apache License 2.0（见 `Sources/NihonList/Resources/OpenCC-LICENSE.txt`）
  <http://www.apache.org/licenses/LICENSE-2.0>
- 本仓库中的位置：搜索与拼写归一化使用的最小映射子集（`SearchTextNormalizer`）。
- 修改说明：仅打包所需的最小词表子集用于检索、高亮定位与拼写答案核对，不改变界面原文显示。
- App 在「关于 → 开源内容」署名「繁简与日文新字体映射：OpenCC（Apache-2.0）」。
