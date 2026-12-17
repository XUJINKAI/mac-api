<script setup lang="ts">
import { ref, onMounted, onUnmounted } from 'vue'
import { Play, ChevronLeft, AudioLines } from '@lucide/vue'
import { request, type Item } from './api'

type Episode = { id: string; title: string; releaseDate?: string; duration?: number }
const props = defineProps<{ show: Item; playingTitle?: string }>()
const emit = defineEmits<{ back: []; failure: [error: unknown] }>()
const episodes = ref<Episode[]>()
const failed = ref(false)
const sending = ref('')
const sent = ref('')
const failure = ref('')
const message = ref('')
let timer: number | undefined
onUnmounted(() => clearTimeout(timer))
const back = ref<HTMLButtonElement>()

function details(item: Episode) {
  const date = item.releaseDate?.slice(0, 10)
  const length = item.duration && item.duration > 0 ? Math.ceil(item.duration / 60) + ' 分钟' : ''
  return [date, length].filter(Boolean).join(' · ')
}

async function load() {
  failed.value = false
  try {
    episodes.value = await request<Episode[]>('music/podcasts/episodes?id=' + encodeURIComponent(props.show.id))
  } catch { failed.value = true }
}

async function playEpisode(id: string) {
  if (sending.value) return
  clearTimeout(timer)
  sending.value = id
  failure.value = sent.value = ''
  try {
    await request('music/podcasts/play', {episodeId: id})
    sent.value = id
    timer = window.setTimeout(() => { sent.value = '' }, 3000)
  } catch (error) {
    emit('failure', error)
    failure.value = id
    message.value = error instanceof Error ? error.message : '播放失败，请重试'
  }
  finally { sending.value = '' }
}

onMounted(() => {
  back.value?.focus({ preventScroll: true })
  load()
})
</script>

<template>
  <div class="result-heading episodes-heading">
    <button ref="back" aria-label="返回搜索结果" @click="emit('back')"><ChevronLeft :size="18"/>节目</button>
    <span :title="show.title">{{ show.title }}</span>
  </div>
  <div class="results episodes">
    <button v-if="failed" class="more" @click="load">单集加载失败，点此重试</button>
    <p v-else-if="!episodes" role="status">正在读取单集…</p>
    <p v-else-if="!episodes.length">暂无可用单集</p>
    <div v-for="episode in episodes" :key="episode.id" class="result-row">
      <button :aria-busy="sending === episode.id" :disabled="!!sending && sending !== episode.id"
        @click="playEpisode(episode.id)">
        <span class="episode-info">
          <strong>{{ episode.title }}</strong>
          <small aria-live="polite">
            <template v-if="playingTitle === episode.title">正在播放 · {{ details(episode) }}</template>
            <template v-else-if="sending === episode.id">正在请求播放…</template>
            <template v-else-if="failure === episode.id">{{ message }}</template>
            <template v-else-if="sent === episode.id">已发送播放请求</template>
            <template v-else>{{ details(episode) }}</template>
          </small>
        </span>
        <AudioLines v-if="playingTitle === episode.title" :size="19" class="playing"/>
        <Play v-else :size="17" aria-label="在 Mac 播客中播放"/>
      </button>
    </div>
  </div>
</template>
