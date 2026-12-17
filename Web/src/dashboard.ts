import type { Webhook, WebhookButton } from './api'

export type Action = {path: string; query?: Record<string,string>; body?: string}
export type Field = {
  name: string; label: string; type: string; default?: string; advanced?: boolean; required?: boolean
  options?: {label: string; value: string}[]
}
export type Item = {
  type?: string; label?: string; script?: string; icon?: string; color?: string
  action?: Action; children?: Item[]; columns?: number; placeholder?: string
  confirm?: string; targets?: {label: string; icon?: string; action: Action}[]; fields?: Field[]
  submit?: string; options?: WebhookButton[]; presentation?: string
}
type Panel = {title: string; icon?: string; children: Item[]; collapsed?: boolean}
export type Dashboard = {
  scripts: Webhook[]
  warning?: string
  dashboard?: {panels: Panel[]; hidden?: string[]; fallback?: Omit<Panel,'children'> & {groupBy?: string}}
}

export function panels({dashboard, scripts}: Dashboard): Panel[] {
  const used = new Set(dashboard?.hidden)
  function visit(item: Item) {
    if (item.script) used.add(item.script)
    if (item.action) used.add(item.action.path)
    item.targets?.forEach(t => used.add(t.action.path))
    item.children?.forEach(visit)
  }
  dashboard?.panels.forEach(panel => panel.children.forEach(visit))
  const groups = new Map<string, Item[]>()
  for (const {path, directory} of scripts) {
    if (used.has(path)) continue
    const key = !dashboard || dashboard.fallback?.groupBy === 'directory' ? directory : ''
    if (!groups.has(key)) groups.set(key, [])
    groups.get(key)!.push({script:path})
  }
  const result = [...dashboard?.panels ?? []]
  for (const [dir, children] of groups) {
    const title = dashboard?.fallback?.title || '其他'
    result.push({icon:'layout-grid', ...dashboard?.fallback, title: dir ? (dashboard ? title + ' · ' : '') + dir : title, children})
  }
  return result
}

export function inputs(script: Webhook): Field[] {
  const fields: Field[] = []
  if (!script.form || script.form.body) fields.push({name:'$body', type:'textarea', label:'正文', ...script.form?.body})
  for (const name of script.parameters) {
    const meta = script.form?.query?.[name]
    if (!script.form || meta) fields.push({name,type:'text',label:name,...meta})
  }
  return fields
}

export function bind(script: Webhook, action: Action, values: Record<string,string>, preset?: WebhookButton) {
  if (script.path !== action.path) throw Error('脚本未注册')
  function resolve(text: string) {
    if (!text.startsWith('$')) return text
    const name = text.slice(1)
    if (!Object.hasOwn(values, name)) throw Error('未定义字段 ' + name)
    return values[name]
  }
  const query = new URLSearchParams()
  for (const [key, raw] of Object.entries(action.query ?? {})) {
    const value = resolve(raw)
    if (value) query.set(key,value)
  }
  for (const name of script.parameters) {
    if (!query.has(name) && Object.hasOwn(values,name) && values[name]) query.set(name,values[name])
  }
  for (const [name,value] of Object.entries(preset?.query ?? {})) query.set(name,value)
  for (const name of query.keys()) if (!script.parameters.includes(name)) throw Error('不支持的参数 ' + name)
  return {body: action.body == null ? values.$body ?? '' : resolve(action.body), query}
}
