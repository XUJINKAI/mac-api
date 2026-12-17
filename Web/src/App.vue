<script setup lang="ts">
import { computed, reactive, ref, onUnmounted, watch, watchEffect, nextTick } from 'vue'
import { TabsRoot, TabsList, TabsTrigger, TabsContent } from 'reka-ui'
import { Music2, Podcast, Volume2, VolumeX, Play, Shuffle,
  Repeat, Repeat1, ChevronRight, ChevronDown, MonitorPlay, CircleQuestionMark, Search, RefreshCw, X } from '@lucide/vue'
import OutputPicker from './OutputPicker.vue'
import Dashboard from './Dashboard.vue'
import WebhookPanel from './WebhookPanel.vue'
import Slider from './Slider.vue'
import SearchBar from './SearchBar.vue'
import PodcastEpisodes from './PodcastEpisodes.vue'
import TransportButtons from './TransportButtons.vue'
import PlaybackHint from './PlaybackHint.vue'
import Cover from './Cover.vue'
import { watchState } from './events'
import { request, fetchPage, type State, type MusicModes, type Item } from './api'
import { MUSIC, PODCASTS, usePanelRouter } from './router'

const { scriptsOpen, selection, expanded, navigate } = usePanelRouter()
const state = reactive<State>({ monitor: false, music: { players: [], sampledAt: 0 } })
const connected = ref(false)
const elapsed = ref(0)
const modes = ref<MusicModes>()
const error = ref('')
const pending = new Set<string>()
const changing = reactive(new Set<'shuffle' | 'repeat'>())
const apiPanel = ref<InstanceType<typeof WebhookPanel>>()
const apiSearch = ref<HTMLInputElement>()
const apiQuery = ref('')
const searchingAPI = ref(false)
async function toggleSearch() {
  searchingAPI.value = !searchingAPI.value
  if (!searchingAPI.value) apiQuery.value = ''
  await nextTick()
  apiSearch.value?.focus()
}
watch(scriptsOpen, open => {
  if (!open) { searchingAPI.value = false; apiQuery.value = '' }
})
const term = ref('')
const show = ref<Item>()
let showButton: HTMLButtonElement | undefined
function viewShow(item: Item, event: MouseEvent) {
  showButton = event.currentTarget as HTMLButtonElement
  show.value = item
}
async function backToShows() {
  show.value = undefined
  await nextTick()
  showButton?.focus({ preventScroll: true })
  showButton = undefined
}
const hits = ref<Awaited<ReturnType<typeof fetchPage>> & { path: string; playlists: boolean; query: string }>()
const loadingMore = ref(false)
const launcher = ref<HTMLElement>()
const library = ref<HTMLDialogElement>()
const libraryOpen = ref(false)
const toolbar = ref<HTMLElement>()
let closing = false
const searching = ref<'search' | 'playlists'>()
const list = ref<HTMLElement>()
const playerPanel = ref<HTMLElement>()
const players = computed(() => state.music.players)
// A disconnected monitor has no authoritative list of dynamic players yet.
watchEffect(() => {
  const id = selection.value
  if (scriptsOpen.value || !connected.value || !state.monitor || !id || id === MUSIC || id === PODCASTS) return
  if (!players.value.some(p => p.id === id)) navigate({}, true)
})
const tabs = computed(() => {
  const items = [
    { id: MUSIC, label: '音乐', icon: Music2, color: 'pink' },
    { id: PODCASTS, label: '播客', icon: Podcast, color: 'purple' },
    ...players.value.filter(p => p.id !== MUSIC && p.id !== PODCASTS).map(p => ({
      id: p.id, label: p.displayName?.replace(/^(Microsoft|Google|Apple) /, '') || p.id.split('.').pop() || p.id,
      icon: MonitorPlay, color: 'blue'
    }))
  ]
  return items.map(item => {
    const player = players.value.find(p => p.id === item.id)
    const primary = connected.value && item.id === state.music.active
    const playing = connected.value && player?.playing
    const name = player?.displayName || item.label
    const playback = connected.value && player && (playing ? '正在播放' : '已暂停')
    const status = [name, primary && '系统主播放器', playback].filter(Boolean).join(' · ')
    const readOnly = item.id !== MUSIC && item.id !== PODCASTS && !primary
    return { ...item, primary, playing, status, readOnly }
  })
})
const tab = computed(() => selection.value || state.music.active || players.value.find(p => p.playing)?.id || MUSIC)
const active = computed(() => players.value.find(p => p.id === tab.value))
const isMusic = computed(() => tab.value === MUSIC)
const isPodcast = computed(() => tab.value === PODCASTS)
const readOnly = computed(() => tabs.value.some(item => item.id === tab.value && item.readOnly))
const disabled = computed(() => !connected.value || readOnly.value || (!isMusic.value && !active.value))
const volume = computed(() => state.volume)
const targetVolume = ref<number>()
const displayedVolume = computed(() => targetVolume.value ?? volume.value?.value)
const settingVolume = ref(false)
const switching = ref(false)
watch([connected, () => volume.value?.outputID, () => volume.value?.canSet], () => {
  targetVolume.value = undefined
}, { flush: 'sync' })

// Keep one write in flight, coalescing intermediate positions on slow links.
async function setVolume(value: number) {
  targetVolume.value = value
  if (settingVolume.value || switching.value) return
  settingVolume.value = true
  try {
    while (targetVolume.value != null) {
      const sent: number = targetVolume.value
      const start = performance.now()
      const result = await request<State['volume']>('volume/set', { value: sent })
      if (targetVolume.value === sent) {
        state.volume = result
        break
      }
      const delay = 50 - (performance.now() - start)
      if (delay > 0) await new Promise(resolve => setTimeout(resolve, delay))
    }
  } catch (e) { report(e) }
  finally {
    settingVolume.value = false
    targetVolume.value = undefined
  }
}
const maximum = computed(() => Math.floor(active.value?.duration || 0))
const seekable = computed(() => maximum.value > 0 && active.value?.position != null)
const position = computed(() => Math.min(maximum.value, Math.max(0, Math.floor((active.value?.position || 0)
  + (active.value?.playing ? elapsed.value * active.value.rate : 0)))))
const subtitle = computed(() => {
  if (!connected.value) return '等待连接 Mac'
  if (!state.monitor) return '系统播放监听暂不可用'
  if (!active.value) return isMusic.value ? '在 Mac 上打开音乐，或搜索资料库' : '在 Mac 上播放播客后显示'
  return [active.value.artist, active.value.album].filter(Boolean).join(' · ')
})
const time = (s: number) => {
  const hours = Math.floor(s / 3600)
  const minutes = Math.floor((s % 3600) / 60)
  const prefix = hours ? hours + ':' + String(minutes).padStart(2, '0') : String(minutes)
  return prefix + ':' + String(s % 60).padStart(2, '0')
}
// Keep Vue subscriptions local to the fields that changed, including removed optional fields.
function patch<T extends object>(current: T, next: T) {
  for (const key in current) if (!(key in next)) delete current[key]
  Object.assign(current, next)
}

let receivedAt = performance.now()
let errorTimer = 0
let revision = 0
const timer = window.setInterval(() => { elapsed.value = (performance.now() - receivedAt) / 1000 }, 300)
const stopWatching = watchState(snapshot => {
  if (snapshot.music.sampledAt !== state.music.sampledAt) {
    state.music.sampledAt = snapshot.music.sampledAt
    receivedAt = performance.now()
    elapsed.value = 0
  }
  state.monitor = snapshot.monitor
  state.music.active = snapshot.music.active
  if (state.volume && snapshot.volume) patch(state.volume, snapshot.volume)
  else state.volume = snapshot.volume
  snapshot.music.players.forEach((player, index) => {
    const current = state.music.players[index]
    if (current?.id === player.id) patch(current, player)
    else state.music.players[index] = player
  })
  state.music.players.length = snapshot.music.players.length
  connected.value = true
}, () => { connected.value = false })
onUnmounted(() => { stopWatching(); clearInterval(timer); clearTimeout(errorTimer) })

const toastSheet = ref<HTMLDialogElement | null>(null)
function report(e: unknown) {
  // A modal dialog sits above document-level toasts.
  toastSheet.value = document.querySelector<HTMLDialogElement>('.dashboard dialog[open]')
  toastSheet.value?.addEventListener('close', () => { toastSheet.value = null }, { once: true })
  error.value = e instanceof Error && e.name === 'TimeoutError' ? '请求超时，未能确认结果'
    : e instanceof TypeError ? '连接中断，未能确认结果'
    : e instanceof Error && e.message ? e.message : '操作失败，请重试'
  clearTimeout(errorTimer)
  errorTimer = window.setTimeout(() => { error.value = '' }, 3200)
}
async function post(path: string, data: object = {}) {
  const key = path + JSON.stringify(data)
  if (!connected.value) return report(new Error('正在重新连接 Mac，命令未发送'))
  if (pending.has(key)) return
  pending.add(key)
  try {
    await request(path, data)
  } catch(e) { report(e) }
  finally { pending.delete(key) }
}
function transport(action: string, data: object = {}) {
  if (disabled.value) return
  if (isMusic.value) return post('music/applemusic/' + action, data)
  if (isPodcast.value) return post('music/podcasts/' + action, data)
  return post('music/' + action, { ...data, player: tab.value })
}
function skip(delta: number) {
  transport('seek', {position:Math.max(0, Math.min(maximum.value, position.value + delta))})
}
const visible = ref(!document.hidden)
function visibilityChanged() { visible.value = !document.hidden }
document.addEventListener('visibilitychange', visibilityChanged)
onUnmounted(() => document.removeEventListener('visibilitychange', visibilityChanged))

const repeatTitle = computed(() => modes.value
  ? { off: '循环已关闭', all: '列表循环', one: '单曲循环' }[modes.value.repeatMode]
  : '循环播放')
const shuffleTitle = computed(() => modes.value
  ? (modes.value.shuffle ? '随机播放已开启' : '随机播放已关闭')
  : '随机播放')
const getModes = () => request<MusicModes>('music/applemusic/modes')

// Changes made in Music do not necessarily change the current track or its SSE metadata.
watch([isMusic, connected, visible, scriptsOpen, () => changing.size, () => !!active.value], (_, __, cleanup) => {
  if (!isMusic.value || !connected.value) modes.value = undefined
  if (scriptsOpen.value || !isMusic.value || !connected.value || !visible.value || changing.size) return
  let cancelled = false
  let timeout: number | undefined
  cleanup(() => { cancelled = true; clearTimeout(timeout) })
  async function refresh() {
    const result = await getModes().catch(() => undefined)
    if (cancelled) return
    if (result?.shuffle !== modes.value?.shuffle || result?.repeatMode !== modes.value?.repeatMode) {
      modes.value = result
    }
    if (result || active.value) timeout = window.setTimeout(refresh, 3000)
  }
  refresh()
})
async function changeMode(action: 'repeat' | 'shuffle') {
  if (disabled.value || changing.has(action)) return
  changing.add(action)
  try {
    const { shuffle, repeatMode } = await getModes()
    const options = action === 'shuffle' ? { enabled: !shuffle } :
      { mode: repeatMode === 'all' ? 'one' : repeatMode === 'one' ? 'off' : 'all' }
    await request('music/applemusic/' + action, options)
  } catch(e) { report(e) }
  finally { changing.delete(action) }
}
function choose(value: string | number) { navigate({ player: String(value) }) }
let swipe: { x: number; y: number; player: string } | undefined
function startSwipe(event: TouchEvent) {
  swipe = undefined
  if (event.touches.length !== 1 || !(event.target instanceof Element)) return
  if (event.target.closest('.slider, .progress, button, form, input, [role="tablist"]')) return
  const touch = event.touches[0]
  swipe = { x: touch.clientX, y: touch.clientY, player: tab.value }
}
function endSwipe(event: TouchEvent) {
  const start = swipe
  swipe = undefined
  if (!start || event.touches.length || start.player !== tab.value || scriptsOpen.value) return
  const touch = event.changedTouches[0]
  const dx = touch.clientX - start.x
  const dy = touch.clientY - start.y
  if (Math.abs(dx) < Math.max(48, Math.abs(dy) * 1.5)) return
  const index = tabs.value.findIndex(item => item.id === start.player)
  const next = tabs.value[index + (dx < 0 ? 1 : -1)]
  if (index >= 0 && next) choose(next.id)
}
function pinSearchTab() {
  if (!closing && !scriptsOpen.value && !selection.value) navigate({ player: tab.value }, true)
}
async function playPlaylist(id: string, shuffle: boolean) {
  if (changing.has('shuffle')) return
  changing.add('shuffle')
  try {
    await post('music/applemusic/play', { id, shuffle })
  } finally { changing.delete('shuffle') }
}
function openLibrary() {
  const dialog = library.value
  if (!dialog || dialog.open) return
  dialog.showModal()
  libraryOpen.value = true
  animateLibrary(dialog, false)
}

// Measure both ways so rotating the phone still returns to the current search bar.
function animateLibrary(dialog: HTMLDialogElement, collapse: boolean) {
  const origin = launcher.value?.getBoundingClientRect()
  if (!origin || matchMedia('(prefers-reduced-motion: reduce)').matches) return
  const top = toolbar.value!.getBoundingClientRect().top - dialog.getBoundingClientRect().top
  const clip = [top, innerWidth - origin.right, dialog.clientHeight - top - origin.height, origin.left]
  const bar = {
    transform: `translateY(${origin.top - top}px)`,
    clipPath: `inset(${clip.map(x => x + 'px').join(' ')} round 14px)`,
  }
  const expanded = { transform: 'translateY(0)', clipPath: 'inset(0px round 0px)' }
  const [motion] = dialog.getAnimations()
  if (motion) {
    const style = getComputedStyle(dialog)
    expanded.transform = style.transform
    expanded.clipPath = style.clipPath
    motion.cancel()
  }
  return dialog.animate(collapse ? [expanded, bar] : [bar, expanded], {
    duration: collapse ? 240 : 350, easing: collapse ? 'cubic-bezier(.4,0,.6,1)' : 'cubic-bezier(.22,.8,.24,1)'
  })
}
async function closeResults() {
  const dialog = library.value
  if (!dialog?.open || closing) return
  closing = true
  revision++
  if (document.activeElement instanceof HTMLInputElement) document.activeElement.blur()
  await animateLibrary(dialog, true)?.finished
  closing = false
  dialog.close()
  libraryOpen.value = false
  loadingMore.value = false
  hits.value = undefined
  show.value = undefined
  showButton = undefined
  searching.value = undefined
}
const playlistsOpen = computed(() => searching.value === 'playlists' || (!searching.value && !!hits.value?.playlists))
watch(scriptsOpen, open => { if (open) closeResults() })
watch(tab, async (current, previous) => {
  const panel = playerPanel.value
  const from = tabs.value.findIndex(item => item.id === previous)
  const to = tabs.value.findIndex(item => item.id === current)
  const animate = panel && from >= 0 && to >= 0 && !scriptsOpen.value && !document.hidden
    && matchMedia('(prefers-reduced-motion: no-preference)').matches
  const oldHeight = animate ? panel.querySelector<HTMLElement>('.now')?.getBoundingClientRect().height : 0
  closeResults()
  term.value = ''
  await nextTick()
  if (scriptsOpen.value || tab.value !== current) return
  list.value?.querySelector('[aria-selected=true]')?.scrollIntoView({inline:'nearest',block:'nearest'})
  const content = panel?.querySelector<HTMLElement>('.now')
  if (!oldHeight || !content) return
  // Only the incoming keyed panel moves. Rapid switches discard its animation with the old DOM.
  const height = content.getBoundingClientRect().height
  const offset = Math.sign(to - from) * Math.min(42, content.clientWidth * 0.09)
  content.animate([
    { opacity: 0.15, transform: `translateX(${offset}px)`, height: oldHeight + 'px' },
    { opacity: 1, transform: 'translateX(0)', height: height + 'px' },
  ], { duration: 235, easing: 'cubic-bezier(.22,.8,.28,1)' })
})
async function search(playlists = false) {
  if (closing) return
  const kind = playlists ? 'playlists' : 'search'
  const query = term.value.trim()
  if (!playlists && !query) return
  pinSearchTab()
  const token = ++revision
  error.value = ''
  searching.value = kind
  loadingMore.value = false
  hits.value = undefined
  show.value = undefined
  showButton = undefined
  if (document.activeElement instanceof HTMLInputElement &&
      (!libraryOpen.value || matchMedia('(pointer: coarse)').matches)) document.activeElement.blur()
  openLibrary()
  const section = isMusic.value ? 'applemusic' : 'podcasts'
  const path = playlists ? 'playlists' : 'search?q=' + encodeURIComponent(query)
  try {
    const endpoint = 'music/' + section + '/' + path
    const page = await fetchPage(endpoint)
    if (token === revision) hits.value = { ...page, path: endpoint, playlists, query }
  } catch(e) {
    if (token === revision) { hits.value = undefined; report(e) }
  }
  finally { if (token === revision) searching.value = undefined }
}
async function loadMore() {
  const current = hits.value
  if (!current?.next || loadingMore.value) return
  loadingMore.value = true
  try {
    const page = await fetchPage(current.path, current.next)
    if (current !== hits.value) return
    current.items.push(...page.items)
    current.next = page.next
  } catch (e) {
    if (current === hits.value) report(e)
  } finally {
    if (current === hits.value) loadingMore.value = false
  }
}
function resultsScrolled(event: Event) {
  const el = event.currentTarget as HTMLElement
  if (el.scrollHeight - el.scrollTop - el.clientHeight < 160) loadMore()
}
</script>

<template>
  <main>
    <header>
      <input v-if="scriptsOpen && searchingAPI" ref="apiSearch" v-model="apiQuery" class="filter" type="search"
        aria-label="搜索 API" placeholder="搜索名称、路径或方法" @keydown.esc.prevent="toggleSearch">
      <template v-else>
        <img class="logo" src="/assets/mark.svg" alt="" width="34" height="34">
        <h1>{{ scriptsOpen ? 'API 手册' : 'Mac 遥控器' }}</h1>
      </template>
      <div class="api-actions">
      <template v-if="scriptsOpen">
        <button aria-label="搜索 API" :aria-expanded="searchingAPI" @click="toggleSearch"><Search :size="21"/></button>
        <button aria-label="刷新 API" :disabled="apiPanel?.loading" @click="apiPanel?.refresh()"><RefreshCw :size="19" :class="{refreshing:apiPanel?.loading}"/></button>
      </template>
      <button class="api-toggle" type="button" :aria-label="scriptsOpen ? '关闭 API 手册' : '打开 API 手册'"
        :title="scriptsOpen ? '返回遥控面板' : 'API 手册'"
        @click="navigate(scriptsOpen ? { player: selection } : { script: expanded })">
        <X v-if="scriptsOpen" :size="24" aria-hidden="true"/>
        <CircleQuestionMark v-else :size="25" aria-hidden="true"/>
      </button>
      </div>
    </header>
    <div class="deck">
    <Transition name="flip">
      <div v-show="!scriptsOpen" class="remote-face" :inert="scriptsOpen">
        <section ref="playerPanel" class="panel player" aria-label="播放控制"
          @touchstart.passive="startSwipe" @touchend.passive="endSwipe" @touchcancel="swipe = undefined">
          <TabsRoot class="player-content" :model-value="tab" @update:model-value="choose">
            <div ref="list">
              <TabsList aria-label="播放器">
                <TabsTrigger v-for="item in tabs" :key="item.id" :value="item.id"
                  :aria-label="item.status" @click="choose(item.id)">
                  <span v-if="item.playing" class="bars" aria-hidden="true"><i/><i/><i/><i/></span>
                  <component v-else :is="item.icon" :class="item.color" :size="18" aria-hidden="true"/>
                  <span class="tab-label" :class="{primary:item.primary}">{{ item.label }}</span>
                  <span v-if="item.playing" class="playing-dot" aria-hidden="true" />
                </TabsTrigger>
              </TabsList>
            </div>
            <TabsContent :key="tab" :value="tab" class="now">
              <div class="cover">
                <img v-if="active?.artwork" :src="active.artwork" alt="当前封面">
                <Cover v-else />
              </div>
              <div class="controls" :class="{ 'read-only': readOnly }">
                <div class="metadata">
                  <h2 :title="active?.title" :class="{ filename: active?.title && /\.\w{2,4}$/.test(active.title) }">{{ active?.title || (active ? '无标题' : '暂无播放') }}</h2>
                  <p v-if="subtitle" class="byline" :title="subtitle">{{ subtitle }}</p>
                </div>
                <PlaybackHint :enabled="connected && readOnly">
                  <div class="progress">
                    <Slider :value="position" :max="maximum || 1" label="播放进度" :disabled="disabled || !seekable"
                      @commit="transport('seek', {position:$event})" />
                    <div class="times"><span>{{ time(position) }}</span><span>{{ maximum ? '−' + time(maximum-position) : '–:––' }}</span></div>
                  </div>
                </PlaybackHint>
                <PlaybackHint :enabled="connected && readOnly">
                  <div class="transport" :class="{five:isMusic}">
                    <button v-if="isMusic" class="mode" :class="{on:modes?.shuffle}" :disabled="disabled"
                      :aria-busy="changing.has('shuffle')" :aria-pressed="modes?.shuffle" :title="shuffleTitle"
                      aria-label="随机播放" @click="changeMode('shuffle')"><Shuffle/></button>
                    <TransportButtons :is-podcast="isPodcast" :playing="!!active?.playing" :disabled="disabled"
                      :can-skip="!!active && (!isPodcast || seekable)" @transport="transport" @skip="skip"/>
                    <button v-if="isMusic" class="mode" :class="{on:modes?.repeatMode && modes.repeatMode !== 'off'}"
                      :aria-label="repeatTitle" :title="repeatTitle" :aria-pressed="modes && modes.repeatMode !== 'off'"
                      :aria-busy="changing.has('repeat')" :disabled="disabled" @click="changeMode('repeat')">
                      <Repeat1 v-if="modes?.repeatMode === 'one'"/><Repeat v-else/>
                    </button>
                  </div>
                </PlaybackHint>
              </div>
            </TabsContent>
          </TabsRoot>
          <section class="sound">
            <OutputPicker :volume="volume" :connected="connected" :busy="settingVolume"
              @failure="report" @switching="switching=$event"/>
            <div class="levels">
              <button class="volume-toggle" :disabled="!connected || switching || !volume?.canMute" :aria-label="volume?.muted ? '取消静音' : '静音'"
                @click="post(volume?.muted ? 'volume/unmute' : 'volume/mute')">
                <VolumeX v-if="volume?.muted" /><Volume2 v-else />
              </button>
              <Slider live :max="100" :value="displayedVolume ?? 0" label="系统音量" :disabled="!connected || switching || !volume?.canSet"
                @commit="setVolume"/>
              <b>{{ displayedVolume != null ? displayedVolume + '%' : '—' }}</b>
            </div>
          </section>
          <div v-if="isMusic || isPodcast" ref="launcher" class="launcher">
            <SearchBar v-model="term" :music="isMusic" @focusin="pinSearchTab"
              @search="search()" @playlists="search(true)"/>
          </div>
        </section>
        <Dashboard :active="!scriptsOpen" @failure="report"/>
      </div>
    </Transition>
    <Transition name="flip">
      <WebhookPanel ref="apiPanel" :term="apiQuery" v-show="scriptsOpen" :active="scriptsOpen" :inert="!scriptsOpen" :expanded="expanded"
        @select="navigate({ script: $event })" @missing="navigate({ script: '' }, true)" />
    </Transition>
    </div>
    <dialog id="library" ref="library" :aria-label="isMusic ? '音乐资料库' : '播客搜索'" @cancel.prevent="show ? backToShows() : closeResults()">
      <div class="library-content">
        <div ref="toolbar" class="library-toolbar">
          <button class="collapse" aria-label="收起列表" title="收起" @click="closeResults"><ChevronDown :size="22"/></button>
          <SearchBar v-model="term" :music="isMusic" :searching="searching" :playlists-open="playlistsOpen"
            @search="search()" @playlists="playlistsOpen ? closeResults() : search(true)"/>
        </div>
        <PodcastEpisodes v-if="show" :show="show" :playing-title="connected && active?.playing ? active.title : undefined"
          @failure="report" @back="backToShows"/>
        <div v-else-if="searching || hits" class="result-heading" role="status">
          <span v-if="searching">{{ playlistsOpen ? '正在读取歌单…' : '正在搜索…' }}</span>
          <span v-else-if="hits">{{ hits.playlists ? '歌单' : '“' + hits.query + '”' }} · {{ hits.items.length }}{{ hits.next ? '+' : '' }}</span>
        </div>
        <div v-if="hits" v-show="!show" class="results" @scroll.passive="resultsScrolled">
          <p v-if="!hits.items.length">{{ hits.playlists ? '暂无歌单' : '没有找到相关结果' }}</p>
          <div v-for="item in hits.items" :key="item.id" class="result-row">
            <template v-if="hits.playlists">
              <span class="playlist-name">{{ item.title }}</span>
              <button class="playlist-action" :disabled="!connected" title="随机播放"
                :aria-label="'随机播放歌单 ' + item.title" @click="playPlaylist(item.id, true)"><Shuffle :size="18"/></button>
              <button class="playlist-action" :disabled="!connected" title="顺序播放"
                :aria-label="'顺序播放歌单 ' + item.title" @click="playPlaylist(item.id, false)"><Play :size="17"/></button>
            </template>
            <button v-else :disabled="isMusic && !connected"
              @click="isMusic ? post('music/applemusic/play', {id:item.id}) : viewShow(item, $event)">
              <span>{{ item.title }}<small>{{ item.artist }}</small></span>
              <Play v-if="isMusic" :size="16" />
              <ChevronRight v-else :size="18" class="blue" aria-label="查看单集"/>
            </button>
          </div>
          <button v-if="hits.next" class="more" :disabled="loadingMore" @click="loadMore">
            {{ loadingMore ? '正在加载…' : '加载更多' }}
          </button>
        </div>
        <div class="mini-player">
          <img v-if="active?.artwork" :src="active.artwork" alt="">
          <Music2 v-else-if="isMusic"/><Podcast v-else/>
          <div class="metadata">
            <h2>{{ active?.title || (active ? '无标题' : '暂无播放') }}</h2>
            <p class="byline">{{ subtitle }}</p>
          </div>
          <div class="transport">
            <TransportButtons :is-podcast="isPodcast" :playing="!!active?.playing" :disabled="disabled"
              :can-skip="!!active && (!isPodcast || seekable)" @transport="transport" @skip="skip"/>
          </div>
        </div>
      </div>
    </dialog>
    <Teleport :to="toastSheet || '#library'" :disabled="!libraryOpen && !toastSheet">
      <button class="toast" role="alert" v-if="error" @click="error = ''">{{ error }} <X :size="16"/></button>
    </Teleport>
  </main>
</template>
