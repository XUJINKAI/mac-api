# 自定义遥控面板

启用 Webhook 后，在 `config.json` 同一目录创建 `dashboard.yaml`。面板只读取此 YAML 文件，脚本元数据只读取同名 JSON。刷新网页或从 API 手册返回遥控页就会重新读取。文件缺失时按脚本目录生成区块。解析失败时沿用当前进程上一次成功读取的配置，并在页面提示。

```yaml
version: 1
panels:
  - title: 常用
    icon: star
    children:
      - type: composer
        placeholder: 输入要回显的内容
        targets:
          - { label: 回显, icon: send, action: /c/notify/echo }
      - type: button
        label: 测试回显
        icon: play
        color: green
        action: { path: /c/notify/echo, body: Hello }

fallback:
  title: 其他
  icon: layout-grid
  collapsed: false
hidden: []
```

路径使用 `/api/webhooks` 中的完整路径，包含配置的前缀。组件只能调用已注册脚本，缺失的脚本显示为不可用。未引用的脚本进入 fallback 区块，设置 `groupBy: directory` 可按目录拆开。`hidden` 是从自动排布中排除的路径数组，不能限制 HTTP 访问。API 手册仍列出所有已注册脚本。面板内容可由访问服务的客户端读取，请勿写入密钥。

## 组件

每个区块包含 `title`、可选 `icon` 和 `children`。子项按数组顺序显示。

| type | 用法 |
|---|---|
| auto（默认） | `{script: /c/notify/echo}` 复用脚本表单。无字段直接显示按钮，有预设参数则显示按钮组，有输入字段则打开表单。 |
| grid、row、stack | 用 children 嵌套。grid 的 columns 默认为 2，范围 1–6。 |
| group、divider | 带 label 的折叠组或单独的分隔线。 |
| button | 点击执行，可用 confirm 指定确认文字。 |
| buttons | 复用 JSON 的 form.buttons 或指定 options，格式相同。 |
| composer | targets 为 label、可选 icon 与 action 的数组，共用正文输入框，默认选择第一项。支持 Command/Ctrl + Enter。 |
| form | 默认弹出表单。presentation 可设 sheet、inline 或 collapse。 |

单脚本组件使用 `script` 或 `action` 二选一。后者可写路径字符串或包含 path、query 和 body 的对象。label 可覆盖脚本标题。按钮颜色有 blue、pink、orange、purple、green、red。图标有 tv、music、radio、bell、power、speaker、send、zap、house、monitor、play、terminal、star 和 layout-grid。

## 多字段表单

```yaml
version: 1
panels:
  - title: 提醒
    children:
      - type: form
        label: 新建提醒
        presentation: sheet
        submit: 创建
        fields:
          - {name: message, type: textarea, label: 内容, required: true}
          - {name: time, type: time, label: 时间, required: true}
          - name: repeat
            type: select
            label: 重复
            advanced: true
            default: "once"
            options:
              - {label: 仅一次, value: "once"}
              - {label: 每天, value: "daily"}
        action:
          path: /remind
          body: $message
          query: {at: $time, repeat: $repeat}
```

此例需要自备声明 at 和 repeat 参数的 /remind 脚本。字段支持 text、textarea、number、time、select。变量引用占据整个值，按字面量传递，不执行表达式。查询参数必须在脚本 JSON 的 parameters 中声明。

## 输出设备

点击音量条旁的设备图标切换 macOS 默认音频输出。在「API 手册 → 多媒体控制 API → 音量 → 全部声音输出设备」点「测试」可查看并复制各设备 ID，包括已隐藏的在线设备。也可以执行 `./dist/mac-api --list-outputs`。ID 由 Core Audio 的设备 UID 摘要生成。修改 `config.json` 后重启服务生效。

```json
{
  "audioOutputs": [
    { "id": "耳机接口的ID", "name": "音箱", "icon": "speaker" },
    { "id": "手机的ID", "name": "手机", "icon": "smartphone" }
  ],
  "hiddenAudioOutputs": ["要隐藏的设备ID"]
}
```

- `audioOutputs` 设置显示顺序、别名和图标。name 和 icon 均可省略。未配置的新设备自动排在后面，使用系统名称。别名和图标只影响遥控器。
- 支持的图标有 speaker、smartphone、headphones、monitor、tv、laptop、bluetooth、radio、tablet、audio-lines、airplay 和 usb。未配置或未知图标显示 headphones。
- `hiddenAudioOutputs` 按 ID 隐藏设备，同时禁止通过切换接口选中它们。省略或留空表示不隐藏任何设备。当前输出始终显示，即使已隐藏，切走后才会消失。
- 仅显示在线且可以作为默认输出的设备及当前输出。菜单不会主动连接蓝牙设备或调整音量。音量和静音控件按设备能力启用。
