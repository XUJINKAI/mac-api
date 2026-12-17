import Foundation
import Yams

struct Dashboard: Codable, Sendable {
    struct Action: Codable, Sendable {
        let path: String
        let body: String?
        let query: [String: String]?

        init(from decoder: Decoder) throws {
            if let path = try? decoder.singleValueContainer().decode(String.self) {
                self.path = path
                body = nil
                query = nil
            } else {
                let data = try decoder.container(keyedBy: CodingKeys.self)
                path = try data.decode(String.self, forKey: .path)
                body = try data.decodeIfPresent(String.self, forKey: .body)
                query = try data.decodeIfPresent([String: String].self, forKey: .query)
            }
        }
    }

    struct Option: Codable, Sendable {
        let label: String
        let value: String
    }
    struct Field: Codable, Sendable {
        let name: String
        let label: String
        let type: String
        let required, advanced: Bool?
        let `default`: String?
        let options: [Option]?
    }
    struct Target: Codable, Sendable {
        let icon: String?
        let label: String
        let action: Action
    }
    struct Item: Codable, Sendable {
        let type, label, icon, color, script, confirm, placeholder, submit, presentation: String?
        let columns: Int?
        let children: [Item]?
        let targets: [Target]?
        let action: Action?
        let fields: [Field]?
        let options: [ScriptForm.Button]?

        func validate(depth: Int) throws {
            guard depth < 10 else { throw Invalid() }
            switch type ?? "auto" {
            case "grid", "stack", "row", "group":
                guard let children, (1...6).contains(columns ?? 2) else { throw Invalid() }
                for child in children { try child.validate(depth: depth + 1) }
            case "divider": break
            case "composer":
                guard let targets, !targets.isEmpty else { throw Invalid() }
            case "auto", "button", "buttons", "form":
                guard (script == nil) != (action == nil) else { throw Invalid() }
                if let fields {
                    guard Set(fields.map(\.name)).count == fields.count else { throw Invalid() }
                    for field in fields {
                        guard ["text", "textarea", "select", "number", "time"].contains(field.type),
                            field.type != "select" || field.options?.isEmpty == false
                        else { throw Invalid() }
                    }
                }
            default: throw Invalid()
            }
        }
    }
    struct Panel: Codable, Sendable {
        let title: String
        let icon: String?
        let children: [Item]
    }
    struct Fallback: Codable, Sendable {
        let title, icon, groupBy: String?
        let collapsed: Bool?
    }
    struct Invalid: Error {}
    let version: Int
    let panels: [Panel]
    let hidden: [String]?
    let fallback: Fallback?

    static func parse(_ yaml: String) throws -> Self {
        let config = try YAMLDecoder().decode(Self.self, from: yaml)
        guard config.version == 1 else { throw Invalid() }
        for panel in config.panels {
            for child in panel.children { try child.validate(depth: 0) }
        }
        return config
    }
}

actor DashboardStore {
    struct Response: Encodable, Sendable {
        let dashboard: Dashboard?
        let scripts: [ScriptCatalog.Entry]
        let warning: String?
    }
    private let file: URL
    private var lastGood: Dashboard?
    private var source: String?

    init(folder: URL) { file = folder.appendingPathComponent("dashboard.yaml") }

    func read(_ mount: ScriptMount?) throws -> Response {
        guard let mount else { return Response(dashboard: nil, scripts: [], warning: nil) }
        let scripts = try mount.list()
        var warning: String?
        do {
            let yaml = try String(contentsOf: file, encoding: .utf8)
            if yaml != source {
                lastGood = try Dashboard.parse(yaml)
                source = yaml
            }
        } catch CocoaError.fileReadNoSuchFile {
            lastGood = nil
            source = nil
        } catch {
            warning = lastGood == nil ? "无法读取 dashboard.yaml，已按目录展示" : "面板配置有误，沿用上次配置"
        }
        return Response(dashboard: lastGood, scripts: scripts, warning: warning)
    }
}
