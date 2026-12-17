<script setup lang="ts">
import { onMounted, onUnmounted, ref, watch } from 'vue'
import { Check, Copy, Play } from '@lucide/vue'

import TestResult from './TestResult.vue'
import type { TestRequest } from './endpoints'
const props = defineProps<{ command: string; request:TestRequest; disabled?:boolean }>()
const testing = ref<TestRequest>()
const panel = ref<HTMLElement>()
const code = ref<HTMLElement>()
const feedback = ref('')
let timer: number | undefined

function reset() {
  clearTimeout(timer)
  feedback.value = ''
}

async function copy() {
  reset()
  const text = props.command
  let copied = false
  try {
    await navigator.clipboard.writeText(text)
    copied = true
  } catch {
    // Plain HTTP on a LAN may not expose the async Clipboard API.
    if (!code.value || text !== props.command) return
    const range = document.createRange()
    range.selectNodeContents(code.value)
    const selection = window.getSelection()
    selection?.removeAllRanges()
    selection?.addRange(range)
    try { copied = document.execCommand('copy') } catch { /* Leave the command selected. */ }
    if (copied) selection?.removeAllRanges()
  }
  if (!code.value || text !== props.command) return
  feedback.value = copied ? '已复制' : '请手动复制'
  timer = window.setTimeout(reset, 2200)
}

watch(() => props.command, reset)
onMounted(() => panel.value?.scrollIntoView({ block: 'nearest' }))
onUnmounted(reset)
</script>

<template>
  <section ref="panel" class="preview" aria-label="cURL 命令">
    <div class="bar">
      <strong>cURL 命令</strong>
      <button class="test" :disabled="disabled || !!testing" @click="testing=request">
        <Play :size="14" fill="currentColor"/>测试
      </button>
      <button @click="copy" aria-live="polite">
        <Check v-if="feedback === '已复制'" :size="15"/><Copy v-else :size="15"/>
        {{ feedback || '复制' }}
      </button>
    </div>
    <pre tabindex="0"><code ref="code">{{ command }}</code></pre>
    <small v-if="request.method==='POST'">测试会实际执行此命令</small>
    <TestResult v-if="testing" :request="testing" @close="testing=undefined"/>
  </section>
</template>

<style scoped>
.preview {
  position:relative;background:var(--inset);border-radius:13px;padding:0 12px 12px;
  margin-top:1px;scroll-margin-bottom:16px;transform-origin:20px top
}
.preview::before {
  content:"";position:absolute;left:12px;top:-8px;border:8px solid transparent;
  border-top:0;border-bottom-color:var(--inset)
}
.bar {display:flex;align-items:center;gap:9px;flex-wrap:wrap;font-size:13px}
.test {margin-left:auto}
small {display:block;margin-top:7px;color:var(--muted);font-size:12px}
button {color:var(--tint);font-weight:500;height:40px;padding:0 3px;gap:5px}
pre {
  margin:0;background:#202339;color:#f0f3ff;border-radius:9px;padding:12px;
  font:13px/1.55 ui-monospace,monospace;white-space:pre-wrap;overflow-wrap:anywhere;
  max-height:32dvh;overflow:auto;user-select:text;-webkit-user-select:text
}
code {font:inherit}
@media(prefers-reduced-motion:no-preference) {
  .preview {animation:reveal .18s ease-out}
  @keyframes reveal {from {opacity:0;transform:translateY(-5px) scale(.98)}}
}
</style>
