export type Player = {
  id: string; displayName?: string; playing: boolean; title: string; artist: string; album: string
  artwork?: string; duration?: number; position?: number; rate: number
}
export type MusicModes = { shuffle: boolean; repeatMode: 'all' | 'off' | 'one' }
export type State = {
  monitor: boolean
  music: { active?: string; players: Player[]; sampledAt: number }
  volume?: { device: string; muted?: boolean; value?: number; canSet: boolean; canMute: boolean }
}
export type Item = { id: string; title: string; artist: string }

async function fetchJSON(path: string, payload?: object) {
  const response = await fetch('/api/' + path, payload === undefined ? {} : {
    method: 'POST', headers: {'Content-Type':'application/json'}, body: JSON.stringify(payload)
  })
  const data = await response.json().catch(() => null)
  if (!response.ok) throw new Error(data?.error?.message || data?.message || '操作失败 · ' + response.status)
  return { data, response }
}

export async function request<T>(path: string, payload?: object): Promise<T> {
  return (await fetchJSON(path, payload)).data
}

export async function fetchPage(path: string, cursor?: string) {
  const suffix = cursor ? (path.includes('?') ? '&' : '?') + 'cursor=' + encodeURIComponent(cursor) : ''
  const { data, response } = await fetchJSON(path + suffix)
  return { items: data as Item[], next: response.headers.get('X-Next-Cursor') }
}

type WebhookField = { label: string; required?: boolean }
export type WebhookButton = { label: string; query: Record<string, string> }
export type Webhook = {
  path: string
  directory: string
  parameters: string[]
  form?: {
    title?: string
    body?: WebhookField
    query?: Record<string, WebhookField>
    buttons?: WebhookButton[]
  }
}

export async function runWebhook(path: string, body: string, query: URLSearchParams) {
  const url = new URL(path, location.origin)
  url.search = query.toString()
  const response = await fetch(url, {
    method: 'POST', mode: 'same-origin', redirect: 'error',
    headers: { 'Content-Type': 'text/plain; charset=utf-8' }, body
  })
  return { ok: response.ok, status: response.status, output: await response.text() }
}
