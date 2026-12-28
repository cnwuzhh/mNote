# 用例清单

优先级：P0 必须通过才能发给用户；P1 重要；P2 次要。`冒烟` = 每次编译都要跑。`人工` = adb 无法可靠模拟，测试 Agent 不执行，由人按 MANUAL_CHECKS.md 检查。

| ID | 名称 | 优先级 | 冒烟 | 文件 | 覆盖 |
|---|---|---|---|---|---|
| TC-INST-01 | 安装并启动 | P0 | ✓ | cases/TC-10-install-brand-login.md | 包名、App 名、启动页 |
| TC-BRAND-01 | 界面里没有 Saber 字样 | P0 | ✓ | cases/TC-10-install-brand-login.md | 去 Saber 品牌 |
| TC-BRAND-02 | 不弹崩溃报告授权 | P0 | ✓ | cases/TC-10-install-brand-login.md | 关闭上游崩溃报告 |
| TC-BRAND-03 | 隐私政策等链接是占位地址 | P1 |  | cases/TC-10-install-brand-login.md | 不指向 Saber 服务 |
| TC-HOME-01 | 首页没有欢迎页 | P1 |  | cases/TC-10-install-brand-login.md | 删除欢迎页 |
| TC-LOGIN-01 | 只能登录自己的 Nextcloud | P1 |  | cases/TC-10-install-brand-login.md | 去掉 Saber 服务器；地址校验修复 |
| TC-LOGIN-02 | 横屏弹出键盘不溢出 | P1 |  | cases/TC-10-install-brand-login.md | 键盘溢出修复 |
| TC-DATA-01 | 数据文件夹叫 mNote | P2 |  | cases/TC-10-install-brand-login.md | 数据目录改名 |
| TC-SET-01 | 新建学习集 | P0 | ✓ | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 1 |
| TC-SET-02 | 导入 PDF | P0 | ✓ | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 2 |
| TC-READ-01 | 阅读工作区 | P0 | ✓ | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 3 |
| TC-EXC-01 | 摘录为卡片（黄） | P0 | ✓ | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 4–5 |
| TC-EXC-02 | 改卡片标题 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 6 |
| TC-EXC-03 | 目录跳转 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 7 |
| TC-EXC-04 | 第 2 页证据句（蓝） | P0 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 8 |
| TC-EXC-05 | 框选图片 | P0 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 9 |
| TC-EXC-06 | 第 3 页易错句（红） | P1 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 10 |
| TC-EXC-07 | 仅高亮、复制、撤销摘录 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 A1 |
| TC-MAP-01 | 拖动改层级（整理模式） | P0 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 11 |
| TC-MAP-02 | 回到原文 | P0 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 14 |
| TC-MAP-03 | 窄边栏与浮层 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | 布局 v2、UC-01 A5 |
| TC-RECALL-01 | 回忆模式 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | 布局 v2 回忆模式 |
| TC-NAV-01 | 全文搜索 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 12 |
| TC-NAV-02 | 第 13 页摘录（绿） | P2 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 13 |
| TC-CARD-01 | 卡片详情编辑与删除 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 15、A4 |
| TC-PERSIST-01 | 重启后数据保留 | P0 | ✓ | cases/TC-20-studyset-reader-excerpt.md | UC-01 步骤 16 |
| TC-UI-01 | 夜读 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 A8 |
| TC-UI-02 | 竖屏 | P2 |  | cases/TC-20-studyset-reader-excerpt.md | UC-01 A6（部分） |
| TC-UI-03 | 模式切换 | P2 |  | cases/TC-20-studyset-reader-excerpt.md | 四模式工具条 |
| TC-INK-01 | 进入手写模式 | P0 | ✓ | cases/TC-30-ink-export.md | UC-02 步骤 1 |
| TC-INK-02 | 笔写、手指滚动 | P0 | ✓ | cases/TC-30-ink-export.md | UC-02 步骤 2–3 |
| TC-INK-03 | 缩放后笔迹位置不变（人工） | P0 |  | cases/TC-30-ink-export.md | UC-02 步骤 4 |
| TC-INK-04 | 荧光笔不盖住文字 | P1 |  | cases/TC-30-ink-export.md | UC-02 步骤 5、B4 |
| TC-INK-05 | 撤销 / 重做 | P0 |  | cases/TC-30-ink-export.md | UC-02 步骤 6 |
| TC-INK-06 | 橡皮 | P0 |  | cases/TC-30-ink-export.md | UC-02 步骤 7 |
| TC-INK-07 | 套索摘录为卡片 | P0 |  | cases/TC-30-ink-export.md | UC-02 步骤 8–9、B5 |
| TC-INK-08 | 手指书写开关 | P1 |  | cases/TC-30-ink-export.md | UC-02 B1 |
| TC-INK-09 | 跨页的一笔 | P2 |  | cases/TC-30-ink-export.md | UC-02 B2 |
| TC-INK-10 | 手写模式下其他操作照常 | P1 |  | cases/TC-30-ink-export.md | UC-02 B3、B7 |
| TC-INK-11 | 笔迹持久化 | P0 | ✓ | cases/TC-30-ink-export.md | UC-02 步骤 10 |
| TC-INK-12 | 很多笔时的流畅度 | P2 |  | cases/TC-30-ink-export.md | UC-02 B6 |
| TC-EXP-01 | 导出带批注的 PDF | P0 |  | cases/TC-30-ink-export.md | UC-02 步骤 11 |
| TC-MAP-04 | 拖到另一张卡片下成为子节点 | P0 |  | cases/TC-40-mindmap-drag.md | 脑图拖动 |
| TC-MAP-05 | 拖成三层 | P0 |  | cases/TC-40-mindmap-drag.md | 脑图拖动 |
| TC-MAP-06 | 带着子节点一起移动 | P0 |  | cases/TC-40-mindmap-drag.md | 脑图拖动 |
| TC-MAP-07 | 不能拖进自己的子孙 | P0 |  | cases/TC-40-mindmap-drag.md | 脑图拖动 |
| TC-MAP-08 | 拖到根节点回到第一层 | P0 |  | cases/TC-40-mindmap-drag.md | 脑图拖动 |
| TC-MAP-09 | 拖到空白处松手 = 取消 | P1 |  | cases/TC-40-mindmap-drag.md | 脑图拖动 |
| TC-MAP-10 | 脑图浮层里拖动，和整理模式一致 | P1 |  | cases/TC-40-mindmap-drag.md | 脑图拖动、布局 v2 |
| TC-MAP-11 | 拖动后重启仍保留 | P0 |  | cases/TC-40-mindmap-drag.md | 脑图拖动、持久化 |
| TC-MAP-12 | 删除父节点后子节点上移 | P1 |  | cases/TC-40-mindmap-drag.md | 脑图拖动、删除撤销 |
| TC-MAP-13 | 回忆模式下拖动不揭开内容 | P2 |  | cases/TC-40-mindmap-drag.md | 回忆模式 |
| TC-MAP-14 | 夜读下拖动 | P2 |  | cases/TC-40-mindmap-drag.md | 夜读 |
| TC-PERSIST-02 | 切到后台后被杀，数据不丢 | P0 |  | cases/TC-50-persistence.md | 持久化 |
| TC-PERSIST-03 | 不经后台直接被杀（记录型） | P2 |  | cases/TC-50-persistence.md | 持久化 |
| TC-PERSIST-04 | 删除的学习集不会回来 | P0 |  | cases/TC-50-persistence.md | 持久化 |
| TC-PERSIST-05 | 损坏的笔迹文件被保留并提示 | P1 |  | cases/TC-50-persistence.md | 反持久化容错 |
| TC-PERSIST-06 | 损坏的学习集文件不影响其他学习集 | P1 |  | cases/TC-50-persistence.md | 反持久化容错 |
| TC-URL-01 | arXiv 论文页链接 | P0 | ✓ | cases/TC-60-url-import.md | 网络链接导入 |
| TC-URL-02 | 直接的 PDF 链接、省略 https | P1 |  | cases/TC-60-url-import.md | 网络链接导入 |
| TC-URL-03 | 不是 PDF 的链接 | P0 |  | cases/TC-60-url-import.md | 网络链接导入 |
| TC-URL-04 | 格式不对的链接 | P1 |  | cases/TC-60-url-import.md | 网络链接导入 |
| TC-URL-05 | 连不上的地址 | P1 |  | cases/TC-60-url-import.md | 网络链接导入 |
| TC-URL-06 | 下载中取消 | P1 |  | cases/TC-60-url-import.md | 网络链接导入 |
| TC-URL-07 | 导入后可改标题，重启后保留 | P1 |  | cases/TC-60-url-import.md | 网络链接导入、重命名 |
| TC-URL-08 | 导入后离线可读 | P1 |  | cases/TC-60-url-import.md | 网络链接导入 |
| TC-URL-09 | 剪贴板里的链接自动填入 | P2 |  | cases/TC-60-url-import.md | 网络链接导入 |
| TC-LINK-01 | 参考文献预览 | P0 | ✓ | cases/TC-70-reading.md | UC-03 A |
| TC-LINK-02 | 图表、章节、外部链接 | P1 |  | cases/TC-70-reading.md | UC-03 A |
| TC-AI-01 | 划词翻译（标记方式） | P0 | ✓ | cases/TC-70-reading.md | UC-03 B（需 TC-AI-SETUP、联网） |
| TC-AI-02 | 解释、同一句两个标记、隐藏与删除 | P1 |  | cases/TC-70-reading.md | UC-03 B |
| TC-AI-03 | 设置：只显示标记、关闭 AI、失败 | P1 |  | cases/TC-70-reading.md | UC-03 B |
| TC-READ-02 | 沉浸阅读 | P1 |  | cases/TC-70-reading.md | UC-03 C |
| TC-UI-04 | 三档主题 | P1 |  | cases/TC-70-reading.md | UC-03 C |
| TC-MAP-15 | 卡片浮层平移 | P1 |  | cases/TC-70-reading.md | UC-03 D |
| TC-MAP-16 | 整理模式原文侧滑页 | P1 |  | cases/TC-70-reading.md | UC-03 E |
| TC-WIN-01 | Windows 安装与启动 | P0 |  | cases/TC-80-windows.md | Windows 版第一档 |
| TC-WIN-02 | Windows 免安装版 | P1 |  | cases/TC-80-windows.md | Windows 版第一档 |
| TC-WIN-03 | Windows 学习集、导入、摘录（鼠标） | P0 |  | cases/TC-80-windows.md | Windows 版第一档 |
| TC-WIN-04 | Windows AI 与引用预览 | P1 |  | cases/TC-80-windows.md | Windows 版第一档 |
| TC-WIN-05 | Windows 数据保留与卸载 | P1 |  | cases/TC-80-windows.md | Windows 版第一档 |
| TC-LOGIN-03 | Nextcloud 登录页能打开（含 http 服务器） | P0 |  | cases/TC-10-install-brand-login.md | 缺陷修复（登录页不打开） |
| TC-NC-03 | 学习集上传到 Nextcloud | P0 |  | cases/TC-90-sync.md | Nextcloud 同步学习集 |
| TC-NC-04 | 远端目录已存在时不报错（405） | P0 |  | cases/TC-90-sync.md | Nextcloud 同步缺陷修复 |
| TC-NC-05 | 换设备 / 重装后恢复学习集 | P0 |  | cases/TC-90-sync.md | Nextcloud 同步学习集 |
| TC-NC-06 | 删除学习集也从 Nextcloud 删除 | P1 |  | cases/TC-90-sync.md | Nextcloud 同步学习集 |
| TC-NC-07 | Saber 笔记列表不出现隐藏目录 | P2 |  | cases/TC-90-sync.md | Nextcloud 同步学习集 |
| TC-DOC-01 | 删除导入的 PDF | P1 |  | cases/TC-20-studyset-reader-excerpt.md | 删除文档 |
| TC-AI-04 | 管理 AI 服务：添加、编辑、设默认、删除 | P1 |  | cases/TC-70-reading.md | AI 服务管理页 |
| TC-AI-05 | 导入配置：合并 / 替换 | P1 |  | cases/TC-70-reading.md | AI 服务管理页 |
| TC-AI-06 | 从 Nextcloud 导入配置 | P1 |  | cases/TC-70-reading.md | AI 服务管理页 |
| TC-WIN-06 | 公司网络（系统代理 / PAC）下能联网 | P0 |  ✓ | cases/TC-80-windows.md | BUG-WIN-HTTP-01 |
| TC-NET-01 | 网络代理设置（平板） | P1 |  | cases/TC-10-install-brand-login.md | 网络代理 |
| TC-UPD-01 | 手动更新（默认） | P1 |  | cases/TC-10-install-brand-login.md | 更新 |
| TC-UPD-02 | 自动更新 | P1 |  | cases/TC-10-install-brand-login.md | 更新 |
| TC-WIN-07 | Windows 更新 | P1 |  | cases/TC-80-windows.md | 更新 |
| TC-DICT-01 | 单词用离线词典（英→中） | P0 | ✓ | cases/TC-70-reading.md | 离线词典 |
| TC-DICT-02 | 日语单词用离线词典（日→中） | P1 |  | cases/TC-70-reading.md | 离线词典 |
| TC-DOC-02 | 文档名称：arXiv 自动取标题、铅笔改名 | P1 |  | cases/TC-20-studyset-reader-excerpt.md | 文档名称 |
| TC-STAT-01 | 浮动阅读时钟：显示、暂停、拖动、样式 | P0 | ✓ | cases/TC-70-reading.md | 阅读统计 |
| TC-STAT-02 | 阅读统计：文档与学习集 | P1 |  | cases/TC-70-reading.md | 阅读统计 |
| TC-STAT-03 | 隐藏 / 显示阅读时钟 | P1 |  | cases/TC-70-reading.md | 阅读统计 |
| TC-SEARCH-01 | 本文搜索（侧栏） | P0 | ✓ | cases/TC-70-reading.md | 搜索 |
| TC-SEARCH-02 | 本学习集搜索与跳转返回 | P0 |  | cases/TC-70-reading.md | 搜索 |
| TC-SEARCH-03 | 学习集页搜索 | P1 |  | cases/TC-70-reading.md | 搜索 |
| TC-SEARCH-04 | 最近搜索 | P1 |  | cases/TC-70-reading.md | 搜索 |

TC-WIN-* 在 Windows 电脑上执行，安装包在 `/home/johnson/mnote-builds/windows/LATEST/`（不在平板编译目录里，见 cases/TC-80-windows.md）。TC-40 的用例需要先按其中的 TC-MAP-SETUP 准备 5 张卡片。TC-AI-* 需要先做 TC-70 里的 TC-AI-SETUP（导入私密 AI 配置，导入后立即删除平板上的副本）。

冒烟顺序：TC-INST-01 → TC-BRAND-01 → TC-BRAND-02 → TC-SET-01 → TC-SET-02 → TC-READ-01 → TC-EXC-01 → TC-INK-01 → TC-INK-02 → TC-INK-11 → TC-URL-01 → TC-LINK-01 → TC-AI-01 → TC-PERSIST-01。

## 维护规则
- 用例 ID 一经发布不改、不复用；功能删除时把用例标为「已废弃」并保留。
- 每次改功能时同步改对应用例，并在 `docs/releases/UNRELEASED.md` 的「本次测试范围」里列出。
