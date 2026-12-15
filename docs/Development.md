# 构建与开发

## 构建

目标环境为 macOS 27、Swift 6.4、Xcode 命令行工具、Node.js 24 和 npm。首次构建会下载 Swift 和前端依赖。

```sh
./build.sh
```

生成本机架构的 `dist/mac-api`，使用本机临时签名。调试构建用 `./build.sh --debug`。打包脚本会先构建前端和监听动态库，再把它们链接到主程序。单独运行 `swift build` 不会完成资源打包。

网页、样式、图标、监听模块及其加载器都随可执行文件分发。Webhook 脚本和配置文件单独部署，详见[使用与配置](Usage.md)。

## 开发检查

```sh
swift test
npm ci --prefix Web --ignore-scripts
node --test Web/tests/*.test.mjs
npm run build --prefix Web
```

测试只处理内存数据和临时文件。不会启动服务器、加载 MediaRemote、执行自定义脚本或发送 Apple Events。实际部署还需单独验证授权、音频设备、播放器行为、断线恢复和脚本执行。

## 代码入口

| 路径 | 内容 |
|---|---|
| [Server.swift](../Sources/MacAPI/Server.swift) | 启动参数、HTTP 路由及请求格式 |
| [Media.swift](../Sources/MacAPI/Media.swift) | 监听子进程、封面和 SSE |
| [Monitor](../Sources/Monitor) | 私有媒体框架适配 |
| [Music.swift](../Sources/MacAPI/Music.swift) | 音乐和播客目录 |
| [PodcastQueue.swift](../Sources/MacAPI/PodcastQueue.swift) | 通过 MediaRemote 定向点播 Apple 播客单集 |
| [Audio.swift](../Sources/MacAPI/Audio.swift) | 默认音频输出设备 |
| [Webhook.swift](../Sources/MacAPI/Webhook.swift) | 路径解析、同名配置和执行器 |
| [Web/src](../Web/src) | Vue、TypeScript、Reka UI 和 Lucide |
