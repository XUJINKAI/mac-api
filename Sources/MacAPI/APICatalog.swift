import Foundation

struct APICatalog: Encodable, Sendable {
    struct Endpoint: Encodable, Sendable {
        let group, title, method, path: String
        let body, hint: String?
    }
    let scripts: [ScriptCatalog.Entry]
    let endpoints = APICatalog.builtins

    static let builtins: [Endpoint] = {
        var items: [Endpoint] = []
        func add(_ group: String, _ title: String, _ path: String, _ body: String? = nil, _ hint: String? = nil) {
            items.append(Endpoint(group: group, title: title, method: body == nil ? "GET" : "POST",
                                  path: path, body: body, hint: hint))
        }
        let system = "服务与状态"
        add(system, "遥控器", "/")
        add(system, "健康检查", "/health")
        add(system, "实时状态", "/events", nil, "持续接收 state 快照和 heartbeat 心跳")
        add(system, "完整状态", "/api/status")
        add(system, "播放状态", "/api/music/status")
        add(system, "当前封面", "/api/artwork/{hash}", nil, "替换为播放器 artwork 中的哈希")
        add(system, "脚本目录", "/api/webhooks")
        add(system, "面板配置", "/api/dashboard")
        add(system, "接口目录", "/api/catalog")
        for (group, path) in [("主播放器", "/api/music/"), ("Apple Music", "/api/music/applemusic/"),
                              ("播客", "/api/music/podcasts/")] {
            let podcast = group == "播客"
            add(group, "播放", path + "play", "", podcast ? "可传 episodeId 字符串点播单集" :
                group == "Apple Music" ? "可传搜索结果的 id，歌单可加 shuffle 布尔值" : "可传 player 指定主播放器")
            add(group, "暂停", path + "pause", "")
            add(group, "跳转", path + "seek", #"{"position":90}"#, "从开头算起的秒数")
            if !podcast {
                for (key, name) in [("toggle", "播放或暂停"), ("stop", "停止"), ("previous", "上一首"), ("next", "下一首")] {
                    add(group, name, path + key, "")
                }
            }
            if group == "主播放器" { continue }
            add(group, "读取状态", path + "status")
            add(group, "搜索", path + "search?q=music", nil, "q 为搜索关键词")
            if podcast {
                add(group, "单集列表", path + "episodes?id=123", nil, "id 为节目 ID")
                add(group, "打开节目", path + "open", #"{"id":"123"}"#, "可加 episodeId 指定单集")
            } else {
                add(group, "播放模式", path + "modes")
                add(group, "歌单列表", path + "playlists")
                add(group, "随机播放", path + "shuffle", #"{"enabled":true}"#)
                add(group, "循环播放", path + "repeat", #"{"mode":"all"}"#, "off 关闭，one 单曲，all 全部")
            }
        }
        add("音量", "全部声音输出设备", "/api/volume/outputs/all", nil, "包括已隐藏的在线设备。点击测试查看并复制设备 ID。")
        add("音量", "可用输出设备", "/api/volume/outputs")
        add("音量", "切换输出设备", "/api/volume/output", #"{"id":"设备ID"}"#, "使用可用输出设备列表中的 id")
        add("音量", "读取音量", "/api/volume/status")
        add("音量", "设置音量", "/api/volume/set", #"{"value":35}"#, "0 到 100 的整数")
        for (key, name) in [("up", "增大 5%"), ("down", "减小 5%"), ("mute", "静音"), ("unmute", "取消静音")] {
            add("音量", name, "/api/volume/" + key, "")
        }
        return items
    }()
}
