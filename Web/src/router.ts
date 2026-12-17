import { onUnmounted, ref } from 'vue'

export const MUSIC = 'com.apple.Music'
export const PODCASTS = 'com.apple.podcasts'

type Route = { player?: string } | { script: string }

export function parseRoute(hash: string): Route {
  if (hash === '#/api') return {script:''}
  if (hash === '#/music') return { player: MUSIC }
  if (hash === '#/podcasts') return { player: PODCASTS }
  if (hash === '#/scripts' || hash.startsWith('#/scripts/')) {
    const path = hash.slice('#/scripts'.length)
    return { script: /^(\/[a-zA-Z0-9][a-zA-Z0-9_-]*)+$/.test(path) ? path : '' }
  }
  if (hash.startsWith('#/player/')) {
    try {
      const id = decodeURIComponent(hash.slice('#/player/'.length))
      if (id && !/[/?#]/.test(id)) return { player: id }
    } catch { /* Invalid percent encoding falls back to automatic playback. */ }
  }
  return {}
}

export function routeHash(route: Route): string {
  if ('script' in route) return route.script ? '#/scripts' + route.script : '#/api'
  if (route.player === MUSIC) return '#/music'
  if (route.player === PODCASTS) return '#/podcasts'
  return route.player ? '#/player/' + encodeURIComponent(route.player) : ''
}

export function usePanelRouter() {
  // Keep the inactive panel's selection in memory, never in the URL.
  const scriptsOpen = ref(false)
  const selection = ref<string>()
  const expanded = ref('')

  function navigate(route: Route, replace = false) {
    const hash = routeHash(route)
    if (location.hash !== hash) {
      const url = location.pathname + location.search + hash
      if (replace) history.replaceState(history.state, '', url)
      else history.pushState(null, '', url)
    }
    scriptsOpen.value = 'script' in route
    if ('script' in route) expanded.value = route.script
    else selection.value = route.player
  }

  function restore() { navigate(parseRoute(location.hash), true) }
  restore()
  window.addEventListener('hashchange', restore)
  onUnmounted(() => window.removeEventListener('hashchange', restore))

  return { scriptsOpen, selection, expanded, navigate }
}
