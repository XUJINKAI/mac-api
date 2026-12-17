# mac-api HTTP API

下文以 [示例配置](../Examples/config.json) 的 `http://127.0.0.1:8788` 为基址。无配置时端口为 8787。只读请求使用 GET。原生控制使用 POST，无参数可发空正文，有参数使用 UTF-8 JSON 对象。自定义脚本使用纯文本协议。

## 状态和事件

| 方法 | 路径 | 响应 |
|---|---|---|
| GET | `/` | 内置控制面板 |
| GET | `/health` | `{"ok":true}` 表示 HTTP 服务可以应答 |
| GET | `/api/dashboard` | [面板配置](Dashboard.md)、已注册脚本和可选的配置警告 |
| GET | `/api/catalog` | 内置接口描述和全部已注册脚本 |
| GET | `/api/volume/outputs/all` | 全部在线输出（含隐藏设备）。返回 `id`、显示名 `name`、系统名 `systemName`、可选的 `icon`、`hidden` 和 `current` |
| GET | `/api/volume/outputs` | 在线且允许选择的音频输出，以及当前输出（即使已隐藏），每项包含 `id`、`name` 和可选的 `icon` |
| GET | `/api/status` | 完整状态 |
| GET | `/api/music/status` | 完整状态的 `music` 字段 |
| GET | `/api/volume/status` | 音量对象，无设备时为 `null` |
| GET | `/api/artwork/{hash}` | 当前快照的封面图片，过期返回 404 |
| GET | `/events` | `text/event-stream` |

完整快照示例：

```json
{
  "monitor": true,
  "music": {
    "active": "com.apple.Music",
    "sampledAt": 1780000000000,
    "players": [
      {
        "id": "com.apple.Music",
        "title": "Example",
        "artist": "Artist",
        "album": "Album",
        "playing": true,
        "duration": 180,
        "position": 30,
        "rate": 1
      }
    ]
  },
  "volume": {
    "device": "Mac Speakers",
    "value": 35,
    "muted": false,
    "canSet": true,
    "canMute": true
  }
}
```

`monitor` 表示是否收到有效的监听快照。无主播放器时省略 `active`。每个应用最多一行，按应用标识识别，应用名称可通过 `displayName` 获取。`active` 对应系统返回的主播放器进程，暂停后也可能保留。它与浏览器当前查看的标签相互独立。时间戳为 Unix 毫秒，媒体时长和位置为秒。缺失的数据可以省略，包括 `artwork`（封面相对 URL）、`position`、`duration`、音量值及静音状态。

SSE 建连即发一次 `state` 事件，此后发送完整快照，空闲时每 15 秒发送`heartbeat` 事件。系统媒体通知会触发刷新，另有 5 秒补查。音量每秒检查。监听快照超过 15 秒未更新时清除旧播放器。客户端重连后按新快照恢复。

```js
const events = new EventSource('/events')
events.addEventListener('state', event => console.log(JSON.parse(event.data)))
```

## 通用播放器

目标是执行时的 macOS 主播放器。每项均为 POST。

| 路径 | 正文 |
|---|---|
| `/api/music/play`、`/api/music/pause`、`/api/music/stop` | 空 |
| `/api/music/toggle` | 空，重复请求会再次切换 |
| `/api/music/next`、`/api/music/previous` | 空 |
| `/api/music/seek` | `{"position":90}`，非负秒数 |

通用接口可在 JSON 正文中附加 `player` 字段作为目标保护，例如 `{"player":"com.example.player"}`。第三方应用必须仍为系统主播放器，否则返回 409。监听组件在执行通用指令前还会复核主播放器进程号，变化时丢弃指令。音乐和播客请优先使用下面的专属接口。

管道接收指令后返回 `202 {"accepted":true}`。播放器可能不支持某项操作，实际结果以新快照为准。无监听或无主播放器返回 409。不会用通用接口代替某个指定应用的失败操作。

## Apple Music

仅访问已经启动的音乐应用，首次使用可能需要授权。

| 方法 | 路径 | 说明或正文 |
|---|---|---|
| GET | `/api/music/applemusic/status` | 直接读取歌曲、播放、随机和循环状态 |
| GET | `/api/music/applemusic/modes` | 仅读取播放模式，例如 `{"shuffle":true,"repeatMode":"all"}` |
| GET | `/api/music/applemusic/search?q=关键词` | 搜索音乐资料库，每页最多 20 首 |
| GET | `/api/music/applemusic/playlists` | 用户歌单，每页最多 20 个 |
| POST | `/api/music/applemusic/play` | 空表示继续，或传 `{"id":"搜索或歌单结果中的 id"}`。歌单可加 `"shuffle":true` 随机播放或 `"shuffle":false` 顺序播放。 |
| POST | `/api/music/applemusic/pause`、`/api/music/applemusic/toggle`、`/api/music/applemusic/stop` | 空 |
| POST | `/api/music/applemusic/next`、`/api/music/applemusic/previous` | 空 |
| POST | `/api/music/applemusic/seek` | `{"position":90}` |
| POST | `/api/music/applemusic/shuffle` | `{"enabled":true}` 或 `{"enabled":false}` |
| POST | `/api/music/applemusic/repeat` | `{"mode":"off"}`，另支持 `one` 和 `all` |

搜索和歌单均返回 `[{"id":"…","title":"…","artist":"…"}]`。服务跳过已失效且无法读取名称的项目，继续收集有效结果。播放操作成功返回 `{"ok":true}`，未启动音乐时返回 409。

如果响应头包含 `X-Next-Cursor`，请在原请求中保留原来的查询参数并添加 `cursor`，例如 `GET /api/music/applemusic/search?q=周杰伦&cursor=上一页返回的游标`。下一页沿用首次查询的曲目顺序。没有该响应头表示已到末页。最后一页若仅剩失效记录，可能返回空数组。

服务在内存中保留最近 8 次音乐搜索或歌单查询的结果集，翻页沿用原结果集。服务或音乐应用重启、结果集被淘汰后，旧 ID 或游标会失效。遇到 404 时请去掉游标重新查询。

设置随机和循环后，服务会回读音乐应用的状态，确认生效再返回成功。多次回读仍未确认时返回 409。网页在音乐标签可见时约每 3 秒查询一次 `modes`，以同步在 Mac 上直接修改的设置。播放进度和曲目信息继续通过 SSE 更新。

歌单示例为 `POST /api/music/applemusic/play`，正文 `{"id":"歌单结果中的 id","shuffle":true}`。服务先设置音乐应用的随机开关，确认后再播放指定歌单。这个开关也影响后续播放，不会自动还原。省略 `shuffle` 时沿用应用设置。单曲 ID 或未指定 ID 时传入 `shuffle` 会返回 400。

## 播客

节目搜索和单集查询均使用美国区目录（`country=US`）。这只影响目录查询，不更改 Mac 或 Apple 账户的地区设置。

| 方法 | 路径 | 说明或正文 |
|---|---|---|
| GET | `/api/music/podcasts/status` | 从监听快照取出播客条目，无条目时返回 `null` |
| GET | `/api/music/podcasts/search?q=关键词` | 搜索 Apple 播客目录，最多 20 个节目 |
| GET | `/api/music/podcasts/episodes?id=节目ID` | 用搜索返回的节目 ID 查询最多 50 条单集 |
| POST | `/api/music/podcasts/play` | `{"episodeId":"单集ID"}` 点播指定单集，空正文或 `{}` 继续当前会话 |
| POST | `/api/music/podcasts/pause` | 空，暂停当前播客会话 |
| POST | `/api/music/podcasts/seek` | `{"position":90}`，非负秒数 |
| POST | `/api/music/podcasts/open` | `{"id":"节目ID"}` 打开节目，增加 `"episodeId":"单集ID"` 可指定单集 |

搜索词长度为 1 到 120 个字符。节目搜索结果结构同音乐搜索。单集查询返回 `[{"id":"456","title":"单集标题","releaseDate":"2026-01-01T08:00:00Z","duration":1800}]`。发布日期和时长可能省略，时长单位为秒。

点播使用单集查询返回的 `id`。例如向 `/api/music/podcasts/play` 提交 `{"episodeId":"456"}`，服务通过私有 MediaRemote 接口指定 Apple 播客，提交包含该单集的新队列并请求立即播放。此操作可能替换原队列。回调成功返回 HTTP 202 和 `{"accepted":true}`，实际播放状态请查 SSE 或 `/api/music/podcasts/status`。ID 格式错误返回 400，系统缺少接口或无法建立队列返回 503，队列请求失败返回 502，等待 15 秒未收到回调返回 504。失败时不会再发全局播放命令。

若只需打开详情页，例如节目 ID 为 `123`，单集 ID 为 `456`，可向 `/api/music/podcasts/open` 提交 `{"id":"123","episodeId":"456"}`。两个 ID 均为正整数字符串。返回 `{"ok":true}` 表示系统已将链接交给 Mac 播客，无法据此确认页面已加载或已开始播放。

不指定单集时，继续播放、暂停和跳转由监听组件向已有的播客会话发送。没有会话返回 409，送入管道返回 202，实际变化以 SSE 为准。网页用绝对位置跳转实现后退 15 秒和前进 30 秒。

## 系统音量

下列 POST 均返回操作后回读的音量对象。没有默认设备时返回 503，设备不支持相应操作时返回 409。

| 路径 | 正文 |
|---|---|
| `/api/volume/output` | `{"id":"设备ID"}`，从 outputs 获取。返回切换后的音量对象，设备离线或不允许时返回 409 |
| `/api/volume/set` | `{"value":35}`，整数 0 到 100 |
| `/api/volume/up`、`/api/volume/down` | 空，每次改变 5 个百分点 |
| `/api/volume/mute`、`/api/volume/unmute` | 空 |

## 可选 Webhook

主配置里用 `webhook.enabled` 开关、`prefix` 前缀和 `directory` 目录控制脚本入口。默认关闭。启用后缺省前缀为 `/c`，缺省目录为配置文件旁的 `scripts`。不能占用首段 `api`、`assets`、`events`、`health`。前缀及路径段以字母或数字开头，后续只允许 ASCII 字母、数字、下划线和连字符。

设为 `"prefix": "/"` 时，`scripts/jobs/run.sh` 对应 `POST /jobs/run`。保留路径下的脚本不会出现在列表中，也不能通过 Webhook 调用。

`GET /api/webhooks` 按需扫描配置的脚本目录，按调用路径排序，跳过禁用、重名、不可执行或配置无效的脚本。`directory` 表示脚本所在的相对目录，例如 `jobs/daily`，根目录用空字符串表示。它不含 URL 前缀或本机绝对路径。`timeout` 表示脚本的执行时限（秒）。未启用时返回 `{"enabled":false,"scripts":[]}`。示例配置的响应如下。

```json
{
  "enabled": true,
  "scripts": [{
    "path": "/c/notify/echo",
    "directory": "notify",
    "timeout": 5,
    "parameters": ["msg"],
    "form": { "title": "回显文本", "body": { "label": "消息", "required": true } }
  }]
}
```

每次收到 `POST /c/notify/echo` 时，服务单独查找 `notify/echo` 对应的可执行文件，再读同目录的 `echo.json`，不依赖扫描结果。支持后缀 `.sh`、`.bash`、`.zsh`、`.py`、`.rb`、`.js`、`.pl`。脚本必须有可执行权限和有效的解释器声明。忽略符号链接。脚本路径相对根目录最多 12 段，每段最多 101 个字符。不存在返回 404，多个可执行文件同名返回 409。

以下为可选的 `echo.json` 默认值。文件名去掉脚本扩展名再加 `.json`。不使用 `echo.sh.json` 或全局覆盖表。

```json
{
  "enabled": true,
  "timeout": 30,
  "concurrency": 2,
  "parameters": ["msg"]
}
```

- `enabled: false` 隐藏此脚本，返回 404。
- 超时范围 1–600 秒，并发范围 1–16。所有脚本总并发上限为 16。超限立即返回 429，不排队、不自动重试。
- `parameters` 列出允许的查询参数，空数组表示不接受参数。名称以小写英文字母开头，后续可用小写字母、数字及下划线，最多 64 个字符。保留 `hook_` 开头和 `_proxy` 结尾的名字。
- 配置最多 64 KiB。JSON 语法、字段类型或数值范围错误时不执行脚本，返回 500。

### 脚本表单

在脚本同名 JSON 中添加可选的 `form`。例如下面的脚本从正文接收内容，从查询参数 `topic` 接收可选的主题。

```json
{
  "parameters": ["topic"],
  "form": {
    "title": "记录笔记",
    "body": { "label": "内容", "required": true },
    "query": { "topic": { "label": "主题" } }
  }
}
```

- 省略 `form` 时，网页显示正文和所有可用查询参数。提供 `form` 后，只显示其中声明的字段。`"form": {}` 用于无参数脚本。`title` 缺省时使用脚本名。
- `body` 使用多行输入框。`query` 的键必须在允许的查询参数中，空值不会发送。每个字段用 `label` 指定名称，`required` 默认为 `false`。
- 必填检查仅在网页执行，脚本仍应校验输入。表单可被访问服务的客户端读取，请勿在其中填写密钥。

用 `form.buttons` 将默认的「执行」换成一组按钮。每个按钮用 `label` 指定显示文字，点击后立即发送 POST，附带该按钮的固定查询参数和表单输入。例如下面两个按钮分别发送 `?mode=fast` 和 `?mode=full`。

```json
{
  "parameters": ["mode"],
  "form": {
    "title": "运行检查",
    "buttons": [
      { "label": "快速", "query": { "mode": "fast" } },
      { "label": "完整", "query": { "mode": "full" } }
    ]
  }
}
```

声明 `buttons` 时至少提供一个按钮，每个按钮都需要非空标题和至少一个固定参数。参数名须在 `parameters` 中，且不能与 `form.query` 的输入框重名，参数值使用非空字符串。脚本仍需校验允许的值。点问号可切换预览并复制各按钮的 cURL 命令，不会执行脚本。

### 输入与输出

- 请求正文按 UTF-8 原样传给第一个参数 `$1`，空正文对应空字符串，不经过 shell 拼接。正文最多 64 KiB，不接受 NUL 字符。
- 查询值按表单规则解码一次，`+` 表示空格，字面加号写作 `%2B`。重复、非法或未允许的参数返回 400。值以同名环境变量传入。
- 工作目录为脚本所在目录。环境包含 `PATH`、`LANG`、`HOME`、`hook_method`、`hook_path` 和允许的查询参数。不会自动传递服务的其他环境变量。脚本自行读取所需配置和密钥。
- 标准输入关闭。**标准输出逐字节作为 HTTP 正文**，保留换行，类型为 `text/plain; charset=utf-8`。标准错误保留在服务端。退出码 0、100、105 分别映射到 200、400、405，其他退出码返回 500。服务超时返回 504，输出超出 1 MiB 返回 502。
- 示例脚本只回显文本，其他自定义脚本可能有副作用。只有可信脚本可以放入已启用的目录。

```sh
curl -X POST http://127.0.0.1:8788/c/notify/echo --data-binary 'Hello'
curl -X POST http://127.0.0.1:8788/c/notify/echo --url-query 'msg=你好 100% + A&B'
```
