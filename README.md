<p align="center">
  <img src="assets/HandyLexicon.png" width="112" height="112" alt="HandyLexicon 图标">
</p>

# HandyLexicon · Handy 词库助手

让 [Handy](https://github.com/cjpais/Handy) 记住你在 Mac 上改过的词。比如在两次不同的听写中把 `swiftui` 改成 `SwiftUI`，同步后，下次说到这个词就能直接得到正确的大小写。

A local macOS menu bar companion for Handy. It learns short corrections from edits you make after dictation. No account, API key or extra model is required.

**[下载 HandyLexicon 1.3.1 通用版 DMG](https://github.com/Zikkying/HandyLexicon/releases/download/v1.3.1/HandyLexicon-1.3.1-universal.dmg)** · [所有版本与校验文件](https://github.com/Zikkying/HandyLexicon/releases) · [MIT + NO CLAUDE](LICENSE)

## 安装

支持 **macOS 14 及以上**，Apple 芯片和 Intel Mac 共用同一个安装包。无需编译、安装 Python 或 Xcode。请先安装 [Handy](https://github.com/cjpais/Handy/releases)，下载语音识别模型，确认正常听写，并使用支持 transcription hook 的 Handy 版本。

1. 打开 DMG，将 **HandyLexicon.app** 拖到 **Applications（应用程序）**。弹出磁盘映像，从「应用程序」打开助手。
2. 选择允许使用词库的应用。第一次试用可以点「仅文本编辑」。安装程序会保留已有的第三方听写扩展，检测到冲突时停止并提示。
3. 在「系统设置 → 隐私与安全性 → 辅助功能」允许 HandyLexicon，方便它比对听写后的改词。在菜单栏的「词 → 允许的应用」中可以随时增减应用。
4. 在「文本编辑」新建空文档，使用平常的 Handy 快捷键听写。改一个词，停顿约一秒，再点「词 → 立即同步词库」。普通改词可在「出现一次」里确认，涉及增减、否定等含义的短词对首次即进入「待确认」。

> **首次打开**　当前版本使用临时签名，尚未经过 Apple 公证。若系统拦截，请先确认下载来源并核对 Release 中的 SHA-256。仅在确认信任该版本时，按 [Apple 的说明](https://support.apple.com/zh-cn/102445) 到「系统设置 → 隐私与安全性」选择「仍要打开」。若系统提示恶意软件或文件损坏，请停止安装。

助手使用菜单栏图标。若希望登录后自动启动，可将 App 加入系统登录项。升级时请先退出旧版，在原位置替换 App，保留词库文件夹。旧版由源码安装在 `~/Applications` 的用户应继续使用该位置。

在 Codex 空输入框中，助手会处理粘贴时消失的占位换行，核对完整插入文字后才开始比对。发送清空输入框时会保留最后一次已稳定的改词。

## 它怎么工作

Handy 负责录音和转写。HandyLexicon 通过 Handy 的 [transcription hook](https://github.com/cjpais/Handy#transcription-hook) 在粘贴前应用词库。菜单栏的「词」负责学习和管理词对。词库更新后，下一次听写就能用，不需要重新训练语音模型。

| 你做的事 | 助手的反应 |
| --- | --- |
| 在允许的应用里听写，随后手动改一个词 | 最多观察 30 秒，普通短词对显示在「出现一次」，需人工判断的改动进入「待确认」 |
| 在另一次听写中做相同修改 | 移入「待确认」。同一句里改两处只计一次 |
| 点「立即同步词库」 | 对符合规则的英文大小写改动自动生效。歧义词留给你确认 |
| 选择「加入词库」或「撤销并忽略此词对」 | 立即启用或停用该词对。忽略后保留记录，避免反复学习 |

助手在本地时间凌晨 3 点后，每 5 分钟检查一次。当天第一次满足空闲超过 90 秒、没有正在比对的片段且未暂停收集时，它会同步。Mac 睡眠或助手退出时不会运行。当天已经同步过的新词可以随时手动处理。

### 不用麦克风试一次

如果只想验证安装和替换，可在终端运行下面的例子。它会在你的本机词库里添加一条示例规则，可在「已学习」中撤销。

```sh
printf '%s' '[["notes md","Notes.md"]]' | /Applications/HandyLexicon.app/Contents/MacOS/HandyLexicon --add
printf '%s\n' '打开 notes 点 MD' | /Applications/HandyLexicon.app/Contents/MacOS/HandyLexicon --preview
```

预期输出为 `打开 Notes.md`。`--preview` 只读取标准输入和本机词库，跳过应用名单和输入框观察。要做完全隔离的测试，请使用下方的开发命令。

## 隐私和限制

- **允许范围**按整个应用划分，无法细分到浏览器标签页或网站。助手不录音、不记录键盘、不读取剪贴板。Handy 自身的历史记录、模型和网络设置独立生效。
- **观察方式**依赖 macOS 辅助功能。在本地匹配新插入的片段后，按范围读取修改。超过 1200 个 UTF-16 代码单元、粘贴前有选区、识别到密码框或应用不提供所需接口时，跳过学习。切换应用或输入框会结束观察。
- **保存内容**包括短词对、状态、次数和同步日期。听写原文和修改后的片段只在本机进程间传递，用于比较。短词对本身也可能是人名或其他敏感信息，数据以明文保存在本机。请谨慎设置允许列表。
- **暂停收集**会停止新的学习。已启用的词对仍由 hook 应用，包括退出菜单栏助手之后。要停用替换，可清空允许列表或移走 hook。说到多义词时，优先添加完整短语，减少误改。
- **学习限制**包括大幅改写、输入法还没上屏就发送、单字修改缺少完整分词等。涉及增减、时间或否定的有效短词对只记录，手动确认后才启用。阿拉伯数字、路径和不成词的改动仍会过滤。提交重要文字前请自行核对。

## 可选功能

### 使用本机 Ollama 复核

默认不请求模型。需要辅助判断拼写或同音修改时，在词库文件夹内建一个纯文本文件 `model.txt`，只写一行已安装的本地 Ollama 模型名称。中文候选还需通过拼音比对。模型只收到候选词对和固定判断提示，程序连接 `127.0.0.1:11434/api/chat`。

请确认本机服务使用本地模型且没有把请求转发到外部。名称含 `cloud` 的模型会被跳过。模型不可用、判断不明确或同一原词有多种候选时，词对会留在「待确认」。删除 `model.txt` 即可停用模型复核。

### 写入 Handy 自定义词汇

菜单里的同步只更新助手自己的词库。要把已启用的标准写法也加入 Handy，可以先预览，再完全退出 Handy 并执行第二条命令。

```sh
/Applications/HandyLexicon.app/Contents/MacOS/HandyLexicon --export
/Applications/HandyLexicon.app/Contents/MacOS/HandyLexicon --sync-handy
```

第二条命令会读取并更新 Handy 的 `settings_store.json` 中的 `settings.custom_words`。原有词条会保留。撤销词对后再运行一次，可移除本助手此前添加且已不再使用的词条。写入 Handy 后，这些词也可能在允许列表之外的应用中影响识别。请先备份配置，并留意所用 Handy 版本的配置格式。

## 排查与卸载

| 现象 | 先看这里 |
| --- | --- |
| 没有「词」菜单 | 从「应用程序」打开 HandyLexicon.app |
| 可以替换，学不到新词 | 检查辅助功能、应用 ID 和暂停状态。尝试在「文本编辑」的空文档中重试 |
| 升级后权限失效 | 本机构建采用临时签名，可能需要重新授权 |
| 已纠正却没立即生效 | 查看「出现一次」和「待确认」，必要时手动加入词库 |

卸载前如需撤回已同步至 Handy 的词，先在「已学习」中撤销并再次运行 `--sync-handy`。退出词库助手，按需从登录项和辅助功能移除它。在访达按 `⌘⇧G`，逐项核对后移到废纸篓。

| 位置 | 内容 |
| --- | --- |
| `~/Library/Application Support/com.pais.handy/hooks/transcription` | 仅移除本项目安装的脚本，保留自己定制的 hook |
| `/Applications/HandyLexicon.app` 或 `~/Applications/HandyLexicon.app` | 助手程序 |
| `~/Library/Application Support/org.handylexicon.HandyLexicon/` | 允许列表、可选模型名和 `lexicon.json`。保留此目录即可保留词库 |

## 开发与测试

从源码构建需要 Xcode Command Line Tools，自动回归测试使用 Python 3.9+ 标准库。安装 DMG 可跳过本节。

```sh
./script/build.sh  # 只构建并签名，输出到 dist/HandyLexicon.app
./script/dmg.sh     # 生成通用版磁盘映像和 SHA-256 文件
./script/test.sh   # 规则测试、焦点重试和临时用户目录中的安装与替换测试
```

[Observer.swift](Observer.swift) 跟踪听写片段，[Learning.swift](Learning.swift) 管理候选与词库，[Setup.swift](Setup.swift) 配置应用和听写扩展，[Words.swift](Words.swift) 应用替换，[main.swift](main.swift) 提供菜单和命令行入口。保留的 [Python 脚本](lexicon.py) 供旧命令行工作流使用，安装包不依赖它。自动测试采用虚构样例，不涵盖麦克风、实际辅助功能授权或真实模型质量。提交问题时，请用虚构短句复现，避免上传个人词库、录音或完整配置。

## 许可

本项目采用 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)，版本见[许可作者发布的 v1.0](https://github.com/the-shop/mitnc/tree/v1.0)。许可对 Anthropic 等特定主体设有限制，属于 **source-available（源码公开）**，不符合 [OSI 开源定义第 5 条](https://opensource.org/osd)。具体授权范围以仓库中的许可全文为准。

HandyLexicon 是独立的第三方助手。Handy、Ollama 和模型请单独获取，各自遵循其原有许可。
