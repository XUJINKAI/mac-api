# 播放器支持与 MediaRemote 定向控制实测

## 当前支持范围

mac-api 通过 MediaRemote 读取 macOS 的“正在播放”会话。每个应用标识最多显示一条记录。同一浏览器的多个标签页、同一播放器的多个窗口不能分别选择。只要系统仍保留会话，暂停的应用也可能出现在列表中。仅有声音输出、没有上报播放会话的应用不会自动出现。

| 目标 | 控制路径 | 不在主播放器位置时 |
|---|---|---|
| Apple Music | `/api/music/applemusic/*`，Swift 通过 Apple Events 直接访问已运行的音乐应用 | 仍可操作，包括资料库搜索、选曲、随机和循环。首次访问可能需要自动化授权。 |
| Apple 播客 | `/api/music/podcasts/*`，MediaRemote 定向设置单集队列或控制已有会话 | 支持按单集 ID 请求播放。已有会话可继续播放、暂停和跳转。 |
| 其他应用，包括 IINA 和 Microsoft Edge | `/api/music/*` 通用命令，由系统投递给主播放器 | 只能查看系统提供的信息。网页禁用播放控制，不会尝试切换系统主播放器。 |

### 如何判断能否控制

从 `GET /api/music/status` 读取 `players` 和 `active`。前者列出可见的应用，后者是系统选定的主播放器标识，可能为空。不能用最近出声的时间、当前是否在播放或网页选中的标签推断主播放器。

例如，播客为主播放器时，向 `POST /api/music/pause` 发送 `{"player":"com.colliderli.iina"}` 会得到 HTTP 409。省略 `player` 则会请求暂停主播放器，此时可能暂停播客。**指定其他应用失败后，不要去掉 `player` 自动重试。** 通用命令返回 202 只表示已提交，实际状态以 SSE 或后续查询为准。完整参数见 [HTTP API](API.md)。

## Apple 播客单集点播

通过系统打开带有单集 ID 的节目链接后，Mac 回报的当前单集仍可能是上一集。此时追加普通播放命令会有误播风险。`/open` 只处理链接，网页点播走独立的 `/play` 参数分支。

[PodcastQueue.swift](../Sources/MacAPI/PodcastQueue.swift) 在 Swift 服务进程内调用私有接口 `MRMediaRemoteSetAppPlaybackQueueForPlayer`，目标限定为本机 `com.apple.podcasts` 的 `Podcasts` 播放器。队列内使用 `podcasts://playPodcast?storeTrackId=单集ID` 作为播放标识。直接让系统打开这个标识并不能保证点播。接口缺失或请求失败时返回错误，不模拟界面操作，也不向主播放器补发播放命令。

2026-12-15 在本机预览服务测试，网页选中另一集后，播客回报的标题和时长与所选单集一致，状态变为播放中。通过迷你播放器暂停后回读到进度约 2.15 秒。测试时播客已运行。私有接口的签名和队列格式可能随系统升级变化。

## 扩展独立控制的代价

应用能被系统发现，并不保证它能接收定向命令。下表是评估过的方案，当前版本没有为这些应用实现专属控制。

| 可能的接口 | 可复用部分 | 需要额外处理的部分 |
|---|---|---|
| [Apple Events](https://developer.apple.com/documentation/scriptingbridge/sbapplication)，例如 QuickTime Player | 进程寻址、发送事件、解析响应和超时处理 | 按应用脚本字典映射命令、参数和对象，处理授权及版本差异。音乐的 `hookPlay` 可省略曲目，QuickTime 的 `MVWRplay` 要指定影片文档。QuickTime 字典中的 `pause` 用于录制。 |
| [mpv JSON IPC](https://mpv.io/manual/stable/#json-ipc)，例如 [IINA](https://github.com/iina/iina/issues/3370) | 使用同一协议的播放器可以共用本地 Unix Socket 客户端 | 需要用户启用 `input-ipc-server`，处理连接断开、多窗口和目标实例识别。IPC 本身没有认证，只能向 HTTP 客户端开放预定义操作。 |
| 浏览器媒体接口，例如 Edge、Chrome | 可通过扩展调用网页媒体元素的播放和暂停方法 | 检查过的两款浏览器脚本字典均缺少直接的媒体播放命令。扩展方案需额外安装和授权，还要处理多个标签页、嵌入页面、多个媒体元素及[自动播放限制](https://developer.mozilla.org/en-US/docs/Web/API/HTMLMediaElement/play)。 |

新增适配还需要持续验证目标选择、权限拒绝、应用升级和多播放器并存时的行为。当前保留通用支持，不为这些应用增加专属依赖或配置。项目不使用 UI 自动化，遇到无法确定的目标也不模拟点击或按键。

## MediaRemote 实测

2026-12-15，Apple Silicon，macOS 27.2.1（26B131）。使用与 mac-api 相同的系统 Perl 加载方式，测试本地媒体会话。没有启用 UI 自动化或为第三方应用安装适配器。

可以独立读取各应用的播放状态、标题和进度。读取时指定的播放器也可以完整解析，但写入时系统可能把命令发给主播放器。应用报告支持某条命令、播放器路径已解析、命令回调没有错误，这三项加在一起也不能保证目标正确。

下表记录 `Pause` 的实际接收者。每格用三种调用方式各测一次，合计 24 次。开始测试时所有应用均已暂停，便于排除切歌、播放抢占及自动暂停程序的干扰。通过短暂播放并暂停播客切换主播放器，再回到原有进度。表中依据是回执中的目标应用，不能仅凭仍处于暂停状态判断成功。

| 请求目标 | IINA 为主播放器 | 播客为主播放器 |
|---|---|---|
| 音乐 | 音乐 | 音乐 |
| 播客 | 播客 | 播客 |
| IINA 1.5.2 | IINA | 播客 |
| Microsoft Edge 159 | IINA | 播客 |

前一次以音乐为主播放器的测试中，发往 IINA 和 Edge 的命令也曾转交音乐。该次不计入表格。以上结果只覆盖所测系统、应用、命令及调用身份。

## 验证方法

1. 用 `MRMediaRemoteGetNowPlayingApplicationPID` 记录系统主播放器。用 `MRMediaRemoteGetNowPlayingClients`、`MRMediaRemoteGetPlayersForClient` 和 `MRNowPlayingPlayerPathCreate` 为每个客户端构造包含具体 player 的路径，核对 PID 和应用标识。
2. 通过 `MRMediaRemoteGetSupportedCommandsForPlayer` 确认暂停命令已经启用。排除不处理暂停的附属会话，例如播客的 FollowProxyPlayer。IINA、Edge 均返回了已启用的暂停命令。
3. 分别从下列入口发送暂停，检查返回的 `MRCommandResult.playerPath.client` 的 bundle ID 和进程号。换主播放器后重复。

   - `MRMediaRemoteSendCommandToPlayerWithResult`
   - `MRNowPlayingRequest` 的 `initWithPlayerPath:` 和 `sendCommand:options:queue:completion:`
   - `MRNowPlayingController` 的 `sendCommand:toDestination:options:appOptions:withCompletion:`，使用带播放器路径的 `MRDestination`

4. 对照系统日志。以 Edge 请求为例，调用端将路径解析到了 Edge。相同 command ID 在 `mediaremoted` 的发送记录和结果路径中指向 IINA，错误为空。
5. 经 mac-api 发送带 `player` 的暂停请求时，非主播放器 IINA、Edge 都返回 409，四个播放器的播放状态和进度保持不变。

## 权限线索与工程取舍

本机 ControlCenter 和 NowPlayingTouchUI 的代码签名包含 `com.apple.mediaremote.send-commands`，本项目的监听宿主和主程序均未声明。系统日志的部分内容被隐藏，不能单凭这一差异断定唯一原因。[其他开发者的记录](https://stackoverflow.com/questions/59398483/getting-method-signature-of-mrmediaremotesendcommandtoapp-from-the-mediaplayer-f)也提到定向命令被转交主播放器。苹果公开的 [MPRemoteCommand](https://developer.apple.com/documentation/mediaplayer/mpremotecommand) 用于应用接收和处理媒体命令。

对第三方应用，HTTP 层先检查快照，监听进程发送前再核对主播放器 PID。两次检查之间目标变化时，监听进程会丢弃命令。最后一次核对与系统实际投递之间仍有时间差，无法完全排除主播放器切换的影响。不要用试发暂停或切歌来探测可控性，因为收到结果时其他应用可能已被改变。

## 本地签名对照实验

在同一台 Mac 上，将同一个 Swift 命令行程序复制三份，使用相同签名标识和 ad hoc 签名（`codesign -s -`），仅改变权限声明。程序先用 `SecTaskCopyValueForEntitlement` 读取自身权限，再直接查询 MediaRemote。三份均通过 `codesign --verify --strict`。

| 签名中的权限声明 | 启动和运行时结果 |
|---|---|
| 无 | 正常退出，两个权限值均为空 |
| 仅 `com.apple.security.network.client` | 正常退出，能读到该值为真，MediaRemote 权限为空 |
| 仅 `com.apple.mediaremote.send-commands` | 两次启动均在程序输出前被终止，退出状态 137 |

两次失败时，系统签名验证服务 `amfid` 均记录 `AppleMobileFileIntegrityError Code=-424`，原因是 `The file is adhoc signed but contains restricted entitlements`。因此在此系统版本上，项目的本地签名方式无法授予该权限。即使自行编译并在本机运行，这项检查仍然生效。

两个能启动的版本都返回主播放器 PID 0 和空列表，同时现有 Perl 宿主能读到四个播放器。本轮没有发送播放命令，无法据此判断持有该权限是否足以改变第三方播放器的命令路由。

[Apple TN3125](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) 说明独立可执行文件无法嵌入授权受限权限所需的描述文件。即使改用应用包，也仍需取得所需权限的授权。

## 按应用标识发送的补充实验

参考 [WebKit 测试代码中的接口声明](https://chromium.googlesource.com/external/github.com/WebKit/webkit/%2B/e78e1b72a759be2e387bf71c9652059c3d8d0363/Tools/TestWebKitAPI/Helpers/cocoa/MediaRemoteSoftLink.mm)，通过现有 Perl 宿主调用 `MRMediaRemoteSendCommandToApp`，直接传入目标应用的 bundle ID。播客为主播放器，四个播放器均已暂停。每个目标分别用空 origin 和本地 origin 测试一次 `Pause`，共六次，单独计数。

| 指定目标 | 空 origin 的实际接收者 | 本地 origin 的实际接收者 |
|---|---|---|
| IINA | 播客 | 播客 |
| Edge | 播客 | 播客 |
| 音乐 | 音乐 | 音乐 |

六次回调的错误码均为 0。通过 `commandID` 将调用端的请求与 `mediaremoted` 的 `sendRemoteControlCommand` 请求和响应配对，确认实际接收者。测试前后各播放器的播放状态和进度一致。

截至 2026-12-15，[mediaremote-adapter #48](https://github.com/ungive/mediaremote-adapter/issues/48) 仍在征集按应用发送命令的实现。[Threek](https://github.com/LPFchan/Threek#how-it-works-macos-154) 使用 AppleScript 定向控制可脚本化的应用，回退到 MediaRemote 时控制当前主播放器。这两条线索均未提供通用的非主播放器定向控制方案。
