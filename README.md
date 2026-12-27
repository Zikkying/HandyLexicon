<p align="center">
  <img src="assets/HandyLexicon.png" width="112" height="112" alt="HandyLexicon 图标">
</p>

# HandyLexicon · Handy 词库助手

让 [Handy](https://github.com/cjpais/Handy) 记住你在 Mac 上改过的词。比如连续两次把听写里的 `swiftui` 改成 `SwiftUI`，同步后，下次说到这个词就能直接得到正确的大小写。

A local macOS menu bar companion for Handy. It learns short corrections from edits you make after dictation. No account, API key or extra model is required.

**macOS 14+** · **Swift / Python 标准库** · **[MIT + NO CLAUDE](LICENSE)**

## 它怎么工作

Handy 负责录音和转写。HandyLexicon 通过 Handy 的 [transcription hook](https://github.com/cjpais/Handy#transcription-hook) 在粘贴前应用词库。菜单栏的「词」负责学习和管理词对。词库更新后，下一次听写就能用，不需要重新训练语音模型。

| 你做的事 | 助手的反应 |
| --- | --- |
| 在允许的应用里听写，随后手动改一个词 | 最多观察 30 秒，提取短词对，显示在「出现一次」 |
| 在另一次听写中做相同修改 | 移入「待确认」。同一句里改两处只计一次 |
| 点「立即同步词库」 | 对符合规则的英文大小写改动自动生效。歧义词留给你确认 |
| 选择「加入词库」或「撤销并忽略此词对」 | 立即启用或停用该词对。忽略后保留记录，避免反复学习 |

助手在本地时间凌晨 3 点后，每 5 分钟检查一次。当天第一次满足空闲超过 90 秒、没有正在比对的片段且未暂停收集时，它会同步。Mac 睡眠或助手退出时不会运行。当天已经同步过的新词可以随时手动处理。

## 安装

先安装支持 transcription hook 的 Handy，下载任一合适的语音识别模型，确认普通听写可用。构建需要 Xcode Command Line Tools、Swift 5.7+ 和 `/usr/bin/python3` 3.9+。缺少命令行工具时可以执行 `xcode-select --install`。无需安装 Python 包。

下面的命令只允许在 macOS「文本编辑」里应用词库和学习改词。

```sh
git clone https://github.com/Zikkying/HandyLexicon.git
cd HandyLexicon
./script/install.sh com.apple.TextEdit
open "$HOME/Applications/HandyLexicon.app"
```

1. 点击菜单栏的「词」，选择「允许辅助功能以学习改词…」。在「系统设置 → 隐私与安全性 → 辅助功能」里允许 HandyLexicon。
2. 在「文本编辑」里新建一个空文档，用平常的 Handy 快捷键听写。观察菜单是否出现「正在比对本次听写」。
3. 在原位置改一个词，停顿约一秒，再点「立即同步词库」。第一次修改可以在「出现一次」里直接确认。需要登录后自动启动时，将 App 加入系统的登录项。

安装脚本会先检查已有的应用、hook 和允许列表。任一已存在时都会停止。若你已有自己的 transcription hook，请保留原文件，先看 [入口脚本](transcription) 再决定如何串接。安装不会更改 Handy 快捷键、提示词或模型。

### 增加允许的应用

安装时可传入多个应用的 bundle ID，用空格分隔。在终端查询某个应用的 ID，例如 `osascript -e 'id of app "TextEdit"'`。安装后点「词 → 打开词库文件夹」，编辑 `allowed-apps.txt`，每行一个 ID。下一次听写时生效。列表为空时，hook 原样返回文字。

### 不用麦克风试一次

如果只想验证安装和替换，可在仓库根目录运行下面的例子。它会在你的本机词库里添加一条示例规则，可在「已学习」中撤销。

```sh
printf '%s' '[["notes md","Notes.md"]]' | /usr/bin/python3 -I -B lexicon.py add
printf '%s\n' '打开 notes 点 MD' | "$HOME/Applications/HandyLexicon.app/Contents/MacOS/HandyLexicon" --preview
```

预期输出为 `打开 Notes.md`。`--preview` 只读取标准输入和本机词库，跳过应用名单和输入框观察。要做完全隔离的测试，请使用下方的开发命令。

## 隐私和限制

- **允许范围**按整个应用划分，无法细分到浏览器标签页或网站。助手不录音、不记录键盘、不读取剪贴板。Handy 自身的历史记录、模型和网络设置独立生效。
- **观察方式**依赖 macOS 辅助功能。在本地匹配新插入的片段后，按范围读取修改。超过 1200 个 UTF-16 代码单元、粘贴前有选区、识别到密码框或应用不提供所需接口时，跳过学习。切换应用或输入框会结束观察。
- **保存内容**包括短词对、状态、次数和同步日期。听写原文和修改后的片段只在本机进程间传递，用于比较。短词对本身也可能是人名或其他敏感信息，数据以明文保存在本机。请谨慎设置允许列表。
- **暂停收集**会停止新的学习。已启用的词对仍由 hook 应用，包括退出菜单栏助手之后。要停用替换，可清空允许列表或移走 hook。说到多义词时，优先添加完整短语，减少误改。
- **学习限制**包括大幅改写、输入法还没上屏就发送、单字修改缺少完整分词等。程序会过滤部分数字、时间、否定和含路径的修改，仍可能误判。提交重要文字前请自行核对。

## 可选功能

### 使用本机 Ollama 复核

默认不请求模型。需要辅助判断拼写或同音修改时，在词库文件夹内建一个纯文本文件 `model.txt`，只写一行已安装的本地 Ollama 模型名称。中文候选还需通过拼音比对。模型只收到候选词对和固定判断提示，程序连接 `127.0.0.1:11434/api/chat`。

请确认本机服务使用本地模型且没有把请求转发到外部。名称含 `cloud` 的模型会被跳过。模型不可用、判断不明确或同一原词有多种候选时，词对会留在「待确认」。删除 `model.txt` 即可停用模型复核。

### 写入 Handy 自定义词汇

菜单里的同步只更新助手自己的词库。要把已启用的标准写法也加入 Handy，可以先预览，再完全退出 Handy 并执行第二条命令。

```sh
/usr/bin/python3 -I -B lexicon.py export
/usr/bin/python3 -I -B lexicon.py sync-handy
```

第二条命令会读取并更新 Handy 的 `settings_store.json` 中的 `settings.custom_words`。原有词条会保留。撤销词对后再运行一次，可移除本助手此前添加且已不再使用的词条。写入 Handy 后，这些词也可能在允许列表之外的应用中影响识别。请先备份配置，并留意所用 Handy 版本的配置格式。

## 排查与卸载

| 现象 | 先看这里 |
| --- | --- |
| 没有「词」菜单 | 从当前用户的「应用程序」打开 HandyLexicon.app |
| 可以替换，学不到新词 | 检查辅助功能、应用 ID 和暂停状态。尝试在「文本编辑」的空文档中重试 |
| 重编译后权限失效 | 本机构建采用临时签名，可能需要重新授权 |
| 已纠正却没立即生效 | 查看「出现一次」和「待确认」，必要时手动加入词库 |

卸载前如需撤回已同步至 Handy 的词，先在「已学习」中撤销并再次运行 `sync-handy`。退出词库助手，按需从登录项和辅助功能移除它。在访达按 `⌘⇧G`，逐项核对后移到废纸篓。

| 位置 | 内容 |
| --- | --- |
| `~/Library/Application Support/com.pais.handy/hooks/transcription` | 仅移除本项目安装的脚本，保留自己定制的 hook |
| `~/Applications/HandyLexicon.app` | 助手程序 |
| `~/Library/Application Support/org.handylexicon.HandyLexicon/` | 允许列表、可选模型名和 `lexicon.json`。保留此目录即可保留词库 |

## 开发与测试

```sh
./script/build.sh  # 只构建并签名，输出到 dist/HandyLexicon.app
./script/test.sh   # 规则测试、焦点重试和临时用户目录中的安装与替换测试
```

[Observer.swift](Observer.swift) 跟踪听写片段，[lexicon.py](lexicon.py) 管理候选与词库，[Words.swift](Words.swift) 应用替换，[main.swift](main.swift) 提供菜单和命令行入口。自动测试采用虚构样例，不涵盖麦克风、实际辅助功能授权或真实模型质量。提交问题时，请用虚构短句复现，避免上传个人词库、录音或完整配置。

## 许可

本项目采用 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)，版本见[许可作者发布的 v1.0](https://github.com/the-shop/mitnc/tree/v1.0)。许可对 Anthropic 等特定主体设有限制，属于 **source-available（源码公开）**，不符合 [OSI 开源定义第 5 条](https://opensource.org/osd)。具体授权范围以仓库中的许可全文为准。

HandyLexicon 是独立的第三方助手。Handy、Ollama 和模型请单独获取，各自遵循其原有许可。
