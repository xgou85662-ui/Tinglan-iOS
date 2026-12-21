# 听澜 · 直播翻译浏览器

**[下载最新版未签名 IPA](https://github.com/xgou85662-ui/Tinglan-iOS/releases/latest/download/Tinglan-1.0.0-unsigned.ipa)**　[发布页与校验值](https://github.com/xgou85662-ui/Tinglan-iOS/releases/latest)　[安装说明](https://github.com/xgou85662-ui/Tinglan-iOS/releases/latest/download/Install-zh-CN.txt)

在 iPhone 或 iPad 上打开直播，点 **实时翻译**，一边播放一边读中文字幕。要求 iOS / iPadOS 18.0 或更高版本。默认日语 → 简体中文，也可选英语、韩语、法语、西班牙语、德语。语言支持取决于设备和系统提供的本机模型。

## 安装与第一次使用

1. 打开 [最新版发布页](https://github.com/xgou85662-ui/Tinglan-iOS/releases/latest)，在 Assets 中下载以 `.ipa` 结尾的文件，无需登录 GitHub。
2. **未签名 IPA 无法直接安装**。使用 [Sideloadly](https://sideloadly.io/) 或 [AltStore Classic](https://altstore.io/) 在自己的电脑上用 Apple 账号重签。Windows 上按 Sideloadly 官网提示安装需要的 Apple 组件。用 USB 连接手机并信任电脑，把 IPA 拖入 Sideloadly，确认设备和账号后点 Start。
3. 按设备提示在“设置 → 通用 → VPN 与设备管理”信任对应开发者。如系统要求，前往“设置 → 隐私与安全性 → [开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)”启用、重启并确认。免费个人签名[有效期为 7 天](https://developer.apple.com/help/account/basics/about-your-developer-account)，到期前用同一账号和应用标识重新签名或刷新。
4. 打开听澜，点 **本机试译**，让系统准备翻译语言包。可在飞行模式下修改原文试译，确认文字翻译可离线使用。此步骤不测试声音采集。
5. 回首页选择直播原文，粘贴网址或选择网站。先播放带人声的直播，保持网页内播放，点底部 **实时翻译**。需要时按提示下载语音模型、允许识别和应用内录。若系统弹窗暂停了播放，请再点一次播放。
6. 提示无声时点提示条或底部语言按钮换来源。点双箭头可隐藏地址栏。设置里可调字号、切换双语和竖屏悬浮。字幕记录按钮可回看已完成的句子。

## 怎样选翻译来源

| 来源 | 适用场景 | 注意事项 |
| --- | --- | --- |
| 网页声音 | 没有字幕且系统允许采集声音的播放页 | 系统会弹出录屏授权。只取当前 App 的声音，立即丢弃画面，不打开麦克风。 |
| 网页字幕 | 戴耳机或内录无声，且播放器有原文字幕 | 优先尝试匹配语言的 HTML 字幕轨，也支持部分可见字幕。必要时在播放器中打开原文 CC。不会识别烧录在画面里的文字。 |
| 麦克风 | 页面音轨不可读且没有字幕 | 需主动选择并授权。在安静处用扬声器外放，摘掉耳机。也会收到环境声。 |

[ReplayKit](https://developer.apple.com/documentation/replaykit) 对 AVPlayer 等播放内容有限制，受保护的直播、网页内嵌播放器或网站自己的播放策略可能导致无音频。部分网站会要求登录或使用专用客户端。只支持应用内前台使用，系统全屏播放器和画中画可能看不到叠加字幕。进入新页面或切到后台会停止本次翻译。

## 本地处理和延迟

- iOS 26 及支持的设备优先使用 [SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/) 的连续识别。其他设备使用系统听写，必须通过本机支持检查，并启用 [requiresOnDeviceRecognition](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition)。条件不满足时停止，不转发给在线识别服务。
- [TranslationSession](https://developer.apple.com/documentation/translation/translationsession) 在本机翻译。初次下载苹果语言包、访问直播网站、搜索可能需要网络。听澜没有第三方识别或翻译接口、API 密钥、分析 SDK 或自建服务器，不上传音视频、原文或译文。网站自身可能设置 Cookie，关键词查询会提交给必应。
- 首次收到识别片段立即尝试翻译，未定稿的同一句有变化时约每 0.85 秒更新一次。标点、停顿和识别器的最终结果触发定稿。这个值是调度间隔，实际延迟取决于语音、设备、发热和模型速度。积压时合并修订并限制队列长度，可能跳过过旧片段。
- 最多 160 条已翻译字幕保存在内存中。新会话会清空前一次记录。收藏与显示偏好保存在设备，网站缓存和登录信息可以从设置清除。

## 构建与验证

项目由 XcodeGen 生成，无第三方应用运行库。工作流默认使用 macOS 15 和 Xcode 26.3，手动构建也可选择 macOS 26 和 Xcode 26.6。先执行 Swift 与 JavaScript 检查，关闭签名归档，再用 ditto 与 zip -y 保留文件结构。可以在装有 XcodeGen 的 Mac 上运行以下命令生成工程。

```sh
xcodegen generate
open Tinglan.xcodeproj
```

可选的 `node Tests/webkit.cjs` 使用 Playwright WebKit 在本机回环地址播放生成的 9 秒静音音频，检查两条日文 WebVTT 字幕。需预先安装 Playwright 及其 WebKit 浏览器。

检查包括断句、连续修改、队列上限、网址解析、字幕轨、音频缓冲转换、IPA 结构与 iPhone 模拟器启动。苹果的[翻译模型无法在模拟器上验证](https://developer.apple.com/videos/play/wwdc2024/10117/?time=745)。实际直播音轨可用性、语音和翻译质量、持续运行发热及端到端延迟需要在真机上确认。
