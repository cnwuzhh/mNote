> 0.9.0 测试版：汇总自上次完整测试（mnote-20261127-1238-b74fb533-debug，21/21 通过）以来的全部改动

# 本次改进

本编译与 GitHub 预发布 [v0.9.0](https://github.com/cnwuzhh/mNote/releases/tag/v0.9.0) 代码相同（调试签名，供测试）。

## 新功能
- **Nextcloud 同步学习集**：学习集、PDF、卡片、高亮、笔迹、翻译标记都随 Saber 的端到端加密同步上传和恢复；数据移到 Saber 数据目录下的隐藏文件夹 `.mnote/`（首次启动自动迁移）；删除学习集时服务器上也删除。
- **删除文档**：学习集页长按文档 → 菜单「重命名」「删除文档」；连同从它摘录的卡片、高亮、手写、翻译标记一起删除（其他文档的卡片保留，子卡片上移），8 秒内可撤销。
- **AI 服务管理页**：在 App 里添加 / 编辑 / 删除服务、设默认 / 备用、测试并保存；从本机文件或 Nextcloud 导入配置，预览后选合并或替换。
- 对话框、菜单统一为纸色风格。
- 版本号改为 0.9.0。

## 修复
- Nextcloud 登录时「请授权」对话框出现但登录页没打开：现在打不开 App 内浏览器页时改用系统浏览器，并能复制登录链接、显示原因。
- 远端 `/mNote` 目录被并发创建时同步报 405 中断。
- 数据文件夹无法写入时新建学习集没有任何提示（BUG-WIN-01）：现在会说明原因和路径；之后保存失败会显示「保存失败」提示条。

## 冲突限制
- 同一个学习集在两台设备上同时修改时，以后保存的那一份为准（按文件比较，尚无合并）。

# 本次测试范围

## 安装（重要）
- 版本号从 1.38.0（138000）变为 0.9.0：平板上的旧版本号更高，**必须用 `adb install -r -d <apk>`**（`-d` 允许版本号降低，保留数据）。不要先卸载，否则会丢掉 TC-NC-03 第 1 步要检查的旧数据迁移。
- 首次启动会把学习集从 `files/mnote/` 迁移到 `app_flutter/mNote/.mnote/`：先确认旧学习集都还在（TC-NC-03 第 1 步）。

## 环境准备
- **AI**：按 TC-AI-SETUP 导入私密配置（`/home/johnson/mnote-secrets/ai_providers.json`），导入后立即删除平板上的副本；结果里只写 Key 后 4 位。
- **Nextcloud**：电脑上的 Nextcloud（`http://localhost:8380`）先 `adb reverse tcp:8380 tcp:8380`；测试账号和加密密码记下来（TC-NC-05 恢复时要用）。TC-AI-06 需要事先在网盘里放一个配置文件（例如 `mNote配置/ai_providers.json`），测完从网盘删除。
- 平板需要能上网（AI、URL 导入）。

## 必测（新增或改动，尚未在真机测试过）
| 顺序 | 用例 | 文件 | 说明 |
|---|---|---|---|
| 1 | TC-INST-01、TC-NC-03 第 1 步 | TC-10、TC-90 | 用 `-r -d` 覆盖安装；旧学习集迁移后都在 |
| 2 | TC-LOGIN-03 | TC-10 | Nextcloud 登录页能打开；记录打开的是 App 内浏览器页还是系统浏览器，以及 logcat 相关行 |
| 3 | TC-NC-03、TC-NC-04 | TC-90 | 学习集上传；远端目录已存在 / 被删除后重新登录不报 405 |
| 4 | TC-AI-04、TC-AI-05 | TC-70 | AI 服务管理：添加、测试失败「仍然保存」、设默认、删除（含删唯一服务的警告）、导入合并 / 替换 |
| 5 | TC-AI-06 | TC-70 | 从 Nextcloud 导入配置（未登录提示、浏览、只能选 .json、断网报错） |
| 6 | TC-DOC-01 | TC-20 | 删除文档、撤销、子卡片上移、重启后仍删除、同步到 Nextcloud |
| 7 | TC-NC-06、TC-NC-07 | TC-90 | 删除学习集也从 Nextcloud 删除；Saber 笔记列表不显示 `.mnote` |
| 8 | TC-NC-05 | TC-90 | **最后做**：`pm clear` 后登录同一账号恢复学习集（会清空平板数据），记录恢复用时 |

## 同时（之前编译交代、尚未执行的）
- URL 导入：TC-URL-02 至 TC-URL-09。
- 数据保存：TC-PERSIST-02 至 TC-PERSIST-06。
- 布局 v2 中尚未执行的：TC-EXC-04、TC-EXC-05、TC-EXC-07、TC-MAP-03、TC-RECALL-01、TC-UI-02、TC-UI-03、TC-INK-07、TC-INK-10；TC-CARD-01 第 5 步。

## 回归
- 冒烟用例（INDEX.md 中标「冒烟」的）。
- TC-PERSIST-01（迁移后重启，学习集、卡片、笔迹仍在）、TC-AI-01（翻译仍正常）、TC-LINK-01、TC-SET-01。

## Windows（如果有 Windows 电脑可以测）
- 安装包：`/home/johnson/mnote-builds/windows/LATEST/`（0.9.0），用例 `cases/TC-80-windows.md`（TC-WIN-01 至 TC-WIN-05）。**在普通用户会话里运行**，不要在只允许写工作区的沙箱里运行（BUG-WIN-01 的原因）。结果写在该目录的 `results/RESULTS.md`。

## 人工
- `MANUAL_CHECKS.md` 的 M1–M6（触控笔手感等，需要人用手写笔操作），仍待人工完成，不计入自动结果。

## 不测
- Saber 原有、mNote 未改动的功能（白板笔记本身的编辑等），KNOWN_ISSUES.md 中的不修复项。

## 结果
- 写在本编译目录 `results/RESULTS.md`（模板 `testcases/RESULTS_TEMPLATE.md`）；失败项附截图 / UI dump / 相关 logcat（去掉登录令牌、Cookie、API Key）。
- 按上面「必测」的顺序执行；TC-NC-05 会清空平板数据，放在最后。
