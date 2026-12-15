<script setup lang="ts">
import { SkipBack, SkipForward, Play, Pause, RotateCcw, RotateCw } from '@lucide/vue'

defineProps<{ isPodcast: boolean; disabled: boolean; canSkip: boolean; playing: boolean }>()
const emit = defineEmits<{ transport: [action: string]; skip: [seconds: number] }>()
</script>

<template>
  <button :disabled="disabled || !canSkip" :aria-label="isPodcast ? '后退 15 秒' : '上一首'"
    @click="isPodcast ? emit('skip', -15) : emit('transport', 'previous')">
    <template v-if="isPodcast"><RotateCcw/><small>15</small></template><SkipBack v-else fill="currentColor"/>
  </button>
  <button class="mainButton" :disabled="disabled" :aria-label="playing ? '暂停' : '播放'"
    @click="emit('transport', playing ? 'pause' : 'play')">
    <Pause v-if="playing" fill="currentColor"/><Play v-else fill="currentColor" />
  </button>
  <button :disabled="disabled || !canSkip" :aria-label="isPodcast ? '前进 30 秒' : '下一首'"
    @click="isPodcast ? emit('skip', 30) : emit('transport', 'next')">
    <template v-if="isPodcast"><RotateCw/><small>30</small></template><SkipForward v-else fill="currentColor"/>
  </button>
</template>
