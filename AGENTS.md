# mNote：给 Agent 的说明

本文件说明 mNote 的设计、实现、模块划分和工作方式，供在本仓库里工作的 Agent（以及人）先读。改了架构、目录、流程时请同步更新本文件。

- 仓库：https://github.com/cnwuzhh/mNote
- 设备测试的交接说明在 [`testing/device/`](testing/device/)，发布说明在 [`docs/releases/`](docs/releases/)，已知问题在 [`docs/known-issues.md`](docs/known-issues.md)。

## 1. mNote 是什么

mNote 是面向**安卓平板（横屏为主）**和 **Windows** 的论文阅读与学习 App，工作方式类似 MarginNote：

1. 建一个**学习集**（一组 PDF 加一张脑图）；
2. 读 PDF，划选文字或框选区域，**摘录成卡片**。卡片有颜色，颜色代表含义：定义、实验证据、应用、易错；
3. 卡片自动进入学习集的**脑图**，可以拖动整理成层级；
4. 用**回忆模式**复习（脑图上的卡片内容先隐藏，点开才显示）；
5. 辅助功能包括：
   - 手写批注、导出带批注的 PDF；
   - AI 翻译和解释、离线词典；
   - 引用和链接预览；
   - 搜索（本文 / 本学习集）；
   - 阅读时钟和阅读统计；
   - 从链接或 arXiv 导入；
   - Nextcloud 端到端加密同步；
   - App 内更新、网络代理设置。

mNote 是 [Saber](https://github.com/saber-notes/saber)（手写笔记 App，GPL-3.0）的分支：
- Dart 包名仍是 `saber`，所以 import 写成 `package:saber/...`；
- 安卓包名是 `io.github.cnwuzhh.mnote`；
- mNote 自己的代码几乎都在 `lib/mnote/` 里；
- Saber 原有代码只做了少量接线修改（见 §4.1）。Saber 的笔记、白板等功能仍然保留，首页多了一个「学习集」标签，并且是默认页。

界面语言是**简体中文**，代码、注释和提交信息用英文。

## 2. 工作约定（必须遵守）

- **分支**：
  - 功能开发在分支上做（命名如 `m16-search`），用户同意后才快进合并到 `main` 并发布；
  - 不要直接在 `main` 上开发；
  - 提交者固定为 `git -c user.name=cnwuzhh -c user.email=cnwuzhh@users.noreply.github.com commit ...`。
- **提交前必须全部通过**：
  - `flutter analyze` 必须是 *No issues found*，info 级别也不能有。打包脚本遇到任何 info 都会失败；
  - `flutter test test/mnote --timeout 120s` 全绿；
  - 推送后看 GitHub「Run tests」（跑**全部**测试，不只是 `test/mnote`）。没有跑全量或 CI 时，不要声称「测试通过」。
- **格式**：改完运行 `dart fix --apply <目录>` 和 `dart format lib test`。
  - 本仓库的 lint 要求构造函数写成 `const new(...)` / `new _(...)` 这种新语法；`dart fix` 会自动改好；
  - 用脚本做字符串替换打补丁时，锚点要按**格式化后**的文本写。
- **不要提交**：AI 密钥、签名密钥（keystore 和 `android/key.properties` 已被 git 忽略）、`~/mnote-secrets/` 里的任何东西。
- **界面设计**：
  - 新界面或较大改动先出设计稿（三个方向让用户选），选定后再实现；
  - 视觉沿用已选定的「页边」体系（暖纸色、强调色 `#B4532A`，见 `lib/mnote/theme/mnote_theme.dart`）；
  - 文字至少 12px，不用 emoji；
  - 阅读页不要遮挡右侧 44dp 窄边栏、左下摘录工具条和浮动时钟。
  - 设计稿不在本仓库里：它们在开发机的 `/home/johnson/projects/mNote/design/`（如 `layout-v2`、`clock-v1`、`search-v1`），代码注释里会写出处。
- **测试报告**：
  - 如实说明什么验证过、什么没验证；真机没测就说没测；
  - 评审测试报告时只给意见，不擅自改用例的判定。
- **版本**：版本号的规则见 §9；只有用户要求时才发布。

## 3. 构建环境

| 项 | 说明 |
|---|---|
| 构建服务器 | `h3c-4s-03`，仓库在 `~/mNote`，这里的仓库是准的。先 `source ~/.bashrc` |
| Flutter | 仓库自带子模块 `submodules/flutter`。运行截图测试时要 `export FLUTTER_ROOT=$PWD/submodules/flutter` |
| 外网 | 公司网络下需要代理：`export https_proxy=http://proxy.ims.intel.com:911 http_proxy=$https_proxy no_proxy=localhost,127.0.0.1` |
| PDF 引擎 | pdfrx 3.x（PDFium）。`patches/` 里有构建前后的补丁（如禁用预编译 pdfium），CI 会自动执行 |
| 安卓 SDK | `/home/johnson/Android/Sdk`。真机是 vivo iPA2673（Android 16），用 `adb install -r -d <apk>` 安装 |
| `gh` 命令 | 在开发机上（不在服务器上），用于触发工作流、上传发布文件 |

常用命令：

```bash
flutter analyze
flutter test test/mnote --timeout 120s            # mNote 的测试
flutter test                                      # 全部测试（本机有 9 个 iOS/macOS/登录页 golden 不一致，见 §8）
MNOTE_SCREENSHOTS=1 flutter test --update-goldens test/mnote/workspace_screenshot_test.dart --plain-name "screenshot search"
scripts/mnote_release.sh debug                    # 测试包：analyze + 测试 + APK + 测试资料目录，见 §9
```

## 4. 代码地图

### 4.1 对 Saber 原有代码的修改（接线点）

| 文件 | 改了什么 |
|---|---|
| `lib/main.dart` | 启动时读取 mNote 的设置（`stows.mnote*`）；把学习集目录设为同步数据目录下的隐藏文件夹 `.mnote`（`StudyStore.syncedRoot`），接上同步（`StudyStore.sync = SaberStoreSync()`）；配置 `Net` 代理 |
| `lib/pages/home/home.dart`、`lib/data/routes.dart` | 首页增加「学习集」子页 `HomePage.studySetsSubpage`，对应 `BookshelfPage`；`main.dart` 的 `initialLocation` 把它设为默认页；首页启动时调用 `Updater.onAppStart()` 检查更新 |
| `lib/pages/home/settings.dart` | 设置页增加「阅读」（阅读时钟开关）、「网络」（`NetworkProxySettings`）、「更新」（`UpdateSettings`）三个分组 |
| `lib/data/prefs.dart` | mNote 的设置项，都是 `PlainStow`，名字以 `mnote` 开头：时钟样式 / 位置 / 是否显示、最近搜索、代理、更新方式等。**新增的设置项要同时在 `main.dart` 里加 `waitUntilRead()`** |
| `lib/data/version.dart`、`pubspec.yaml`、`windows/runner/Runner.rc`、`installers/mnote_inno_script.iss` | 版本号 |
| `android/app/src/main/kotlin/io/github/cnwuzhh/mnote/MainActivity.kt` | 平台通道 `mnote/net`（查询系统代理）等 |
| 品牌 | App 名、图标、关于页、去掉指向上游的链接（`test/mnote/no_upstream_urls_test.dart` 会检查） |

### 4.2 `lib/mnote/` 模块

| 目录 | 文件 | 职责 |
|---|---|---|
| `model/` | `models.dart` | 数据模型：`StudySet`、`StudyDoc`、`MCard`（卡片）、`AiNote`（AI 翻译或解释）、`PageRect`（PDF 页面坐标的矩形）、`ExcerptColor`（四种颜色及其含义），以及 JSON 读写 |
| | `text_clean.dart` | 清理摘录文字：合并行尾连字符、去掉多余换行；生成默认卡片标题 |
| `store/` | `study_store.dart` | `StudyStore`：学习集的本地存储（单例 `StudyStore.instance()`）。负责加载、保存（`touch` 延迟约 400ms 合并写入，`flush` 立即写）、导入 PDF、增删卡片和文档（删除文档带撤销窗口）、接收同步下载的文件（`onIncoming`）、从旧目录迁移 |
| | `atomic_file.dart` | 原子写入：先写 `.tmp` 再重命名；同一路径的写入按顺序执行。每次写完调用 `onWritten`，触发同步上传 |
| | `saber_store_sync.dart` | 把 Saber 的 Nextcloud 同步接到学习集：写入或删除文件时加入上传队列；监听下载的文件 |
| `bookshelf/` | `bookshelf_page.dart` | `BookshelfPage`（学习集列表）和 `StudySetPage`（文档列表）。学习集页提供导入 PDF（本地文件或链接）、重命名、阅读统计、AI 开关、删除、搜索侧栏 |
| `reader/` | `workspace_page.dart` | **阅读页 `WorkspacePage`**，最大的文件，结构见 §6 |
| | `mode_toolbar.dart` | 底部工具条：`WorkMode`（摘录 / 手写 / 整理 / 回忆）、`ExcerptTool`（文字 / 框选 / 高亮）、手写工具 |
| | `excerpt_menu.dart` | 选中文字后弹出的深色菜单：颜色、摘录为卡片、仅高亮、翻译、解释、复制 |
| | `edge_rail.dart` | 右侧 44dp 窄边栏：卡片数，「卡片」「脑图」入口，以及每张卡片在页面高度上的色条 |
| | `side_panels.dart` | 卡片面板和脑图浮层的外壳 `OverlayPanel` |
| | `margin_rail.dart` | 页边卡片的排布（纯函数 `layoutMarginCards`） |
| | `pdf_geometry.dart` | 坐标换算：把选中的文字转成逐行矩形（`lineRectsForRanges`）、卡片在视图中的位置、`goToCard`、`hasPageLayout` |
| | `ai_notes.dart` | 「译 / 释」标记和结果面板（包括词典结果） |
| | `link_preview.dart` | 内部链接（参考文献、图、表、章节）的分类和预览卡片 |
| | `source_sheet.dart` | 整理模式下「回到原文」时显示的侧边原文放大 |
| `cards/` | `card_detail_panel.dart` | 卡片详情：标题、原文或图片、批注、标签、颜色、子卡片 |
| `mindmap/` | `mindmap_view.dart` | 横向脑图：根在左；长按卡片拖到另一张卡片上，就成为它的子卡片 |
| `ink/` | `ink_document.dart`、`ink_input_layer.dart`、`ink_paint.dart` | 手写批注：复用 Saber 的 `Stroke`；坐标是 PDF 页面坐标（单位为点，原点在左上）；每个文档存一个 BSON 文件；有撤销 / 重做和套索选择 |
| `export/` | `pdf_export.dart` | 导出带高亮和笔迹的 PDF：每页渲染成图片，所以导出后的文字不能选 |
| `search/` | `text_search.dart` | 纯函数的匹配和摘要：`ShownText`（处理跨行和断字）、`queryKey`、`findIn`、`sentenceAround`（取整句、遇到标题或短行就停）、`searchPage`、`searchNotes`、`rememberSearch` |
| | `search_session.dart` | `SearchSession`（一次搜索：范围是本文还是本学习集、逐页得到结果、当前命中、上一处 / 下一处、目标命中 `want`）；`DocTextSource` / `PdfTextSource`（读取 PDF 文字，App 运行期间缓存）；跨文档跳转用的 `SearchJump` / `SearchOrigin` |
| | `search_panel.dart` | 搜索侧栏界面（设计稿 search-v1 方向 1），阅读页和学习集页共用 |
| `ai/` | `ai_config.dart` | AI 服务配置：`AiProvider`、按任务选服务；用 `flutter_secure_storage` 存储；导入时可合并或替换 |
| | `ai_client.dart` | OpenAI 兼容的流式对话接口（SSE），可取消 |
| | `ai_prompts.dart` | 翻译、解释、词义的提示词 |
| | `ai_settings_page.dart` | 「AI 服务」管理页，可以从 Nextcloud 导入配置 |
| | `nc_files.dart` | 通过 WebDAV 浏览用户的 Nextcloud 文件 |
| `dict/` | `dict_file.dart`、`dictionary.dart` | 离线词典（英→中、日→中），数据在 `assets/dict/`，由 `scripts/build_dicts.py` 生成；`dictQueryFor` 判断选中的内容要不要查词典 |
| `import/` | `url_import.dart`、`arxiv.dart` | 从链接下载 PDF（最大 200MB，可取消）；识别 arXiv 编号并自动取论文标题 |
| `net/` | `net.dart` | `Net`：所有 HTTP 客户端统一按网址决定直连还是走代理（跟随系统 / 手动 / 不使用）。安卓通过平台通道查询，Windows 通过 `windows_proxy.dart`（WinHTTP 和 PAC） |
| | `network_settings.dart` | 设置 → 网络代理 |
| `stats/` | `reading_session.dart` | 一次阅读的计时：页面被覆盖、App 进入后台时暂停，定期保存 |
| | `reading_log.dart` | 每个学习集的阅读记录 `reading.json`，以及按天汇总 |
| | `reading_stats_ui.dart` | 文档和学习集的阅读统计 |
| | `floating_clock.dart` | 浮动电子表时钟（设计稿 clock-v1）：有两种样式，可拖动停靠，长按出菜单（包括「隐藏时钟」） |
| `update/` | `updater.dart`、`update_settings.dart` | 从 GitHub Releases 检查和下载更新，分手动和自动两种方式；安卓安装 APK，Windows 运行安装程序 |
| `theme/` | `mnote_theme.dart` | 「页边」设计变量 `MnotePalette`（通过 `MnotePalette.of(context)` 取用）；阅读主题（日间 / 纸色 / 夜间），由 `mnoteReadingTheme` 全局 `ValueNotifier` 控制；`MnoteThemed` 包装组件；`serifStyle`；夜间模式下 PDF 页面的颜色滤镜 |

模块之间的依赖方向：`model` ← `store` ← 各功能模块 ← `reader/workspace_page.dart` 和 `bookshelf/`。`search/text_search.dart`、`margin_rail.dart` 的排布函数、`reading_log.dart` 的汇总等**纯逻辑不依赖 Flutter 界面**，优先写单元测试。

## 5. 数据与存储

学习集放在 `<Saber 数据目录>/.mnote/`。安卓 debug 包可以用 `adb shell run-as io.github.cnwuzhh.mnote ls app_flutter/mNote/.mnote/sets` 查看。

```
.mnote/sets/<setId>/
  set.json                 学习集：名称、docs[]、cards[]、aiNotes[]、脑图结构（MCard.parentId / order）
  docs/<fileName>.pdf      导入的 PDF（复制进来，不引用原文件）
  ink/<docId>.ink.bson     这个文档的手写笔迹
  images/<file>            框选摘录的区域截图（MCard.image）
  reading.json             阅读记录（ReadingSegment 列表）
```

- `set.json` 用 `AtomicFile` 写入。读取时如果 `set.json` 损坏，就用 `set.json.tmp`；笔迹文件损坏时另存备份，再从空白开始。
- 坐标一律保存成 **PDF 页面坐标**（`PageRect(page, left, top, right, bottom)`，单位是 PDF 点），跟缩放和屏幕无关；显示时再换算（`pdf_geometry.dart`）。
- **同步**：
  - 已登录 Nextcloud 时，`sets/` 下每个文件写入或删除后都会通过 Saber 的上传队列同步到 Nextcloud 的 `/mNote/`。文件名和内容都端到端加密（`.sbe`）；
  - 其他设备下载的文件经 `StudyStore.onIncoming` 应用；
  - 两台设备同时修改时，以后保存的为准，没有合并（已知限制 KL-1）。
- 设置保存在 Saber 的 `stows` 里（`lib/data/prefs.dart`）；AI 服务配置单独保存在安全存储里，不随学习集同步。

## 6. 阅读页 `WorkspacePage`（`reader/workspace_page.dart`）

布局按设计稿 layout-v2 的方案 D。

- **模式**（`WorkMode`）：
  - **摘录** / **手写**（合称阅读模式）：PDF 占满宽度，右侧是窄边栏 `EdgeRail`；
  - **整理**：脑图全屏，「回到原文」打开 `SourceSheet`；
  - **回忆**：脑图上的卡片内容隐藏。
- **右侧浮层只有一个位置**，同一时间只能打开一个：`panel`（`'cards'` / `'map'`）或搜索侧栏（`search != null`）。
  - 打开卡片面板或搜索侧栏时，PDF 会向左平移（`_slideForCards` / `_slideBack`，平移量记在 `_shiftedBy`），而不是重新排版；
  - 新增右侧浮层时要遵守这个规则：打开时关闭其他浮层，并复用平移逻辑。
- **PDF 视图**：
  - 用 pdfrx 的 `PdfViewer.file`；
  - 高亮、AI 标记、搜索命中都画在 `pagePaintCallbacks` 里，坐标从页面坐标换算；
  - 页面坐标换算前先检查 `hasPageLayout(controller)`：`isReady` 为真时，页面布局可能还没有准备好。
- **叠在 PDF 上的东西**（`Stack` 里，后加的在上层）：
  - 框选的矩形；
  - AI 标记和结果面板；
  - 链接预览；
  - 「返回第 n 页」胶囊（跟随链接之后出现）；
  - 搜索跳转后的「返回 〈原文档〉 第 n 页」；
  - 指针监听（用来识别沉浸阅读、记录点按位置）；
  - 浮动时钟（可以隐藏）；
  - 右侧浮层。
- **沉浸阅读**：用户自己向上滚动时隐藏顶栏和工具条。程序触发的跳转不算，所以要用 `_pointers` 和 `_flingUntil` 区分。
- **跨文档跳转**：
  - 打开另一篇文档时，新建 `WorkspacePage(jump:, origin:)`；
  - 已经在跳转出来的页面里再跳时，用 `pushReplacement`，所以只需要一次「返回」就能回到起点。
- **阅读计时**：`readingSession`。别的页面盖住阅读页时（`TickerMode` 变化）暂停；对话框盖住时不暂停。

## 7. 主要流程

- **导入**：
  - 选择本地文件或输入链接（`downloadPdf`），然后 `StudyStore.importPdf` 把 PDF 复制进 `docs/`；
  - 如果是 arXiv 论文，自动取标题（`fetchArxivTitle`）。
- **摘录**：
  1. 选中文字，弹出 `ExcerptMenu`；
  2. 用 `lineRectsForRanges` 得到逐行矩形，用 `cleanExcerptText` 清理文字；
  3. `store.addCard` 保存卡片；
  4. 卡片「飞入」窄边栏或脑图的动画。
  - 框选时把区域截成图片存到 `images/`。
- **AI**：
  - 选中文字后选翻译或解释；
  - 单个词先查离线词典（`dictQueryFor`）；
  - 否则用 `AiClient` 流式生成，结果存成 `AiNote`；
  - 学习集可以关闭 AI（`set.aiDisabled`）。
- **搜索**：
  - `SearchSession.search` 先同步搜卡片和批注，再逐页读取文字（`PdfTextSource`：当前打开的文档用阅读器里那份，其他文档单独打开），对每页调用 `searchPage`；
  - 命中的高亮矩形在要显示时才计算（`_hitRects`）；
  - 跳到命中位置时只滚动、不缩放（`_showHit`）。
- **网络**：所有对外请求都通过 `Net.client()`（AI、链接导入、arXiv、更新检查，Nextcloud 也走同一套代理设置）。测试中会替换掉客户端工厂（见 §8）。

## 8. 测试

- **单元和组件测试**在 `test/mnote/`，大约每个功能一个文件，例如 `search_test.dart`、`reading_stats_test.dart`、`ai_workspace_test.dart`、`persistence_test.dart`。
- `test/mnote/flutter_test_config.dart` 会：
  - 关闭时钟每半秒的刷新，否则 `pumpAndSettle` 无法结束；
  - 调用 `FlavorConfig.setup`，因为 stows 需要它。
- **组件测试的写法**：
  - 测试素材是真实论文 `test/samples/usecases/arxiv-2610.18579v1.pdf`（33 页）；
  - 先 `pdfrxInitialize()`，在 `tester.runAsync` 里建临时 `StudyStore`；
  - 视口设成 `tester.view.physicalSize = Size(1280, 800)`、`devicePixelRatio = 1`；
  - PDF 加载和文字读取是真异步，要交替执行 `runAsync(Future.delayed)` 和 `pump`（参考各测试里的 `frames()` / `until()`）；
  - 测试结束时 `pumpWidget(SizedBox())` 后再 `store.flush()`。
- **可替换的依赖**：

  | 依赖 | 用途 |
  |---|---|
  | `httpClientFactory` | 链接导入 |
  | `aiHttpClientFactory` | AI 请求 |
  | `arxivGet` | arXiv 接口 |
  | `ncFiles` | 浏览 Nextcloud 文件 |
  | `MemoryAiConfigStore` | AI 配置 |
  | `DocTextSource` | 搜索读取的页面文字 |
  | `SearchPanel.debounce` | 输入后等多久才搜索 |
  | `FloatingReadingClock.tickEvery` | 时钟刷新间隔 |
- **截图**：
  - `workspace_screenshot_test.dart` 和 `ai_settings_screenshot_test.dart` 只在 `MNOTE_SCREENSHOTS=1` 时运行，图片输出到 `test/mnote/screenshots/`（已纳入版本管理，打包时会作为参考截图）；
  - 截图测试会加载 Noto CJK 字体、Material 图标字体和 DSEG 字体；
  - 新增场景时，在 `variant` 列表里加一项；
  - 改完界面要截图，并**看过**截图再交付。
- **Saber 的 golden 测试**（iOS / macOS 主题、登录页、GlassyContainer）的参考图是在 CI 容器里生成的。在服务器上跑全量测试时这 9 个会失败，属于环境差异，以 GitHub「Run tests」为准。需要更新这些参考图时，运行 `.github/workflows/update-goldens.yml`。
- **真机测试**：
  - 用例在 `testing/device/cases/TC-*.md`，索引在 `testing/device/INDEX.md`。用例 ID 一经发布不改、不复用；
  - 改了功能就同步改用例，并在 `docs/releases/UNRELEASED.md` 的「本次测试范围」里列出来；
  - 测试 Agent 的交接方式见 `testing/device/AGENT_HANDOFF.md`。
- **常见坑**：
  - `testWidgets(skip:)` 只接受 bool，不能传原因字符串；
  - 用 `Tooltip` 包住会抢走触屏上的长按，改用 `Semantics`；
  - 在 `initState` 里通知 `StudyStore` 的监听者，会触发「setState during build」，要放到 post-frame 回调里做；
  - 列表项已经构建但在屏幕外时，`scrollUntilVisible` 不会滚动，要用 `ensureVisible`；
  - 用私有方法名写的 `dynamic` 调用在测试里调不到，要通过界面上的按钮（ValueKey）去操作。

## 9. 打包与发布

- **测试包**：`scripts/mnote_release.sh debug`。
  - 依次执行 analyze、mNote 测试、`flutter build apk --debug`；
  - 生成 `~/mnote-builds/<编号>/`，里面有 APK、`RELEASE_NOTES.md`、`manifest.json`、测试用例和素材、参考截图、`results/`；
  - 然后把 `UNRELEASED.md` 归档成 `docs/releases/<编号>.md`，并自动提交（不推送）；
  - 测试包要同步到开发机的 `/home/johnson/projects/mNote/builds/`。
- **版本号**：`pubspec.yaml` 写成 `0.9.7+9070`，构建号 = 主.次.修订 × 10，例如 0.9.7 → 9070。
  - 四个文件要一起改：`pubspec.yaml`、`lib/data/version.dart`（`buildNumber`、`buildName`）、`windows/runner/Runner.rc`、`installers/mnote_inno_script.iss`；
  - 安卓 arm64 拆分包的 versionCode 会自动算成 110702 这种形式。
- **正式发布**（用户要求时）：
  1. 把功能分支快进合并到 `main`，改版本号，写 `docs/releases/vX.Y.Z.md`（参照上一版的格式），提交；
  2. 打 tag `vX.Y.Z` 并推送。工作流 `mNote Release` 会构建 Windows 安装程序和免安装包，并创建预发布，说明取自那份 md；
  3. 在服务器上构建正式签名的安卓包：`flutter build apk --release --split-per-abi --target-platform android-arm64 --dart-define=UPDATE_CHECK=false`。用 `apksigner verify --print-certs` 核对证书 SHA-256 是 `e3213d0e…bcc7`；
  4. 安卓包命名为 `mNote_vX.Y.Z_<短 commit>_arm64.apk`，生成 `SHA256SUMS-android.txt`，用 `gh release upload` 上传，再下载回来用 `sha256sum -c` 校验；
  5. 确认 `main` 上的「Run tests」通过。
- **CI 工作流**：

  | 工作流 | 作用 |
  |---|---|
  | `tests.yml` | 「Run tests」：在 PR、推送到 main 和手动触发时运行；功能分支可以用 `gh workflow run tests.yml --ref <分支>` 手动触发 |
  | `mnote-android.yml`、`mnote-windows.yml` | 构建安卓包和 Windows 包 |
  | `mnote-release.yml` | 推送 tag 时运行，创建发布 |
  | `update-goldens.yml` | 更新 golden 参考图 |

  其余是 Saber 原有的工作流，大多会被跳过。

## 10. 已知限制（摘要）

详见 `docs/known-issues.md`：
- 同步没有合并，以后保存的为准；
- 扫描版 PDF 不能选字，也搜不到正文；
- 搜索文字只在 App 运行期间缓存，没有持久索引；
- Windows 版按平板界面设计；
- 还没实现的功能：按功能分别选 AI 服务、导出 AI 配置、页面缩略图和书签、双页视图、间隔复习（FSRS）；
- 「学习集」标签在英文界面下也显示中文。

## 11. 新增功能的检查清单

1. 新界面先有设计稿并经用户选定；在代码注释里写明设计稿名；
2. 逻辑尽量写成纯函数或独立的类，放进对应模块（或新建 `lib/mnote/<模块>/`），并写单元测试；
3. 界面接入时遵守 §6 的浮层和遮挡规则；新增设置项按 §4.1 的方法加；
4. 写组件测试，用 `ValueKey` 标出关键控件；在截图测试里加场景，并看过截图；
5. 在 `testing/device/` 里新增或修改用例，更新 `INDEX.md`；在 `docs/releases/UNRELEASED.md` 写改进说明、已知问题和本次测试范围；
6. 确认 analyze 零问题、`test/mnote` 全绿；推送分支，触发「Run tests」并确认通过；
7. 打测试包，同步到开发机；向用户如实说明完成了什么、没完成什么；
8. 改了架构、目录或流程时，更新本文件。
