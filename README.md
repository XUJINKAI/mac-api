# mac-api

mac-api 让你用手机或电脑上的浏览器遥控 Mac。你可以在网页上控制多媒体播放、调节系统音量，也可以通过 Webhook 调用 Mac 上的本地脚本。

<p align="center">
  <img src="docs/images/mac-api.png" width="600" alt="Mac 遥控器手机界面，左侧为音乐播放、音量和多媒体快捷操作，右侧为 API 手册及 Webhook 分组">
</p>

- **音乐与播客**　搜索 Apple Music 资料库、播放歌单，或搜索 Apple 播客并点播单集。
- **其他播放器**　实时查看 IINA、Edge 等应用的播放进度，控制 macOS 当前的主播放器。
- **脚本调用**　启用 Webhook 后，在播放器下使用[自定义面板](docs/Dashboard.md)，或点右上角的问号按钮查看接口、复制 cURL 和执行脚本。也可以直接发送 POST 请求。默认关闭。

## 构建

在 macOS 27 上准备好 Xcode 命令行工具、Swift 6.4、Node.js 24 和 npm，然后在仓库根目录运行构建脚本。

```sh
./build.sh
```

构建完成后会生成 `dist/mac-api`，网页已打包在可执行文件中。

## 快速启动

登录 Mac 后，在仓库根目录启动服务。默认端口为 `8787`。

```sh
./dist/mac-api
```

在 Mac 上打开 [http://127.0.0.1:8787/](http://127.0.0.1:8787/)。用手机访问时，连接同一局域网，把 `127.0.0.1` 换成 Mac 的局域网 IP。要控制 Apple Music，请先在 Mac 上打开「音乐」。

> 服务默认监听所有网络接口，无需登录。请只在可信网络中使用。

### 试用 Webhook（可选）

用 `--config` 指定[示例配置](Examples/config.json)，在端口 `8788` 启动服务并启用回显脚本。

```sh
./dist/mac-api --config Examples/config.json
```

在 [示例网页](http://127.0.0.1:8788/) 点击右上角的问号按钮，展开「回显文本」，输入 `Hello` 后点「测试」。也可以在另一个终端发送请求，收到 `Hello` 即表示调用成功。

```sh
curl --data-binary 'Hello' http://127.0.0.1:8788/c/notify/echo
```

## 文档

[使用与配置](docs/Usage.md) · [HTTP API 与 Webhook](docs/API.md) · [播放器支持与限制](docs/MediaRemote.md) · [构建与开发](docs/Development.md)

## 许可证

[MIT](LICENSE)
