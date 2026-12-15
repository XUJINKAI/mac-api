<script setup lang="ts">
import { onUnmounted, ref, watch } from 'vue'
import { TooltipProvider, TooltipRoot, TooltipTrigger, TooltipPortal, TooltipContent, TooltipArrow } from 'reka-ui'

const props = withDefaults(defineProps<{ enabled?: boolean; message?: string }>(), {
  enabled: true,
  message: '不是主播放器，无法控制'
})
const open = ref(false)
let timer: number | undefined

function close() {
  clearTimeout(timer)
  open.value = false
}

function showOnClick() {
  if (!props.enabled) return
  clearTimeout(timer)
  open.value = true
  timer = window.setTimeout(close, 2200)
}

watch(() => props.enabled, close)
onUnmounted(() => clearTimeout(timer))
</script>

<template>
  <TooltipProvider :delay-duration="180" disable-closing-trigger disable-hoverable-content>
    <TooltipRoot v-model:open="open" :disabled="!enabled">
      <TooltipTrigger as-child @click="showOnClick">
        <slot />
      </TooltipTrigger>
      <TooltipPortal v-if="enabled">
        <TooltipContent class="playback-hint" :side-offset="5" :collision-padding="10"
          :aria-label="message">
          {{ message }}
          <TooltipArrow class="hint-arrow" />
        </TooltipContent>
      </TooltipPortal>
    </TooltipRoot>
  </TooltipProvider>
</template>
