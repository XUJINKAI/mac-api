<script setup lang="ts">
import { onMounted, onUnmounted, ref } from 'vue'
import { CheckCircle2, CircleAlert, LoaderCircle, Copy, X } from '@lucide/vue'
import type { TestRequest } from './endpoints'

const props = defineProps<{request:TestRequest}>()
const emit = defineEmits<{close:[]}>()
const dialog = ref<HTMLDialogElement>()
const status = ref(0)
const pending = ref(true)
const failed = ref(false)
const elapsed = ref(0)
const output = ref('')
type Device = {id:string; name:string; systemName:string; current:boolean; hidden:boolean}
const devices = ref<Device[]>()
const copied = ref('')
const manual = ref('')
async function copyID(id:string) {
  copied.value = manual.value = ''
  try {
    await navigator.clipboard.writeText(id)
    copied.value = id
  } catch {
    manual.value = id
  }
}
const image = ref('')
const stream = ref(false)
const controller = new AbortController()
let closing = false
let timer: number | undefined
async function close() {
  if (closing) return
  closing = true
  controller.abort()
  const el = dialog.value
  if (el && matchMedia('(prefers-reduced-motion:no-preference)').matches) {
    await el.animate([{opacity:1},{opacity:0,transform:'translateY(12px) scale(.97)'}],{duration:145,easing:'ease-in'}).finished.catch(()=>{})
  }
  el?.close()
  emit('close')
}
onUnmounted(()=>{
  controller.abort()
  clearTimeout(timer)
  if (image.value) URL.revokeObjectURL(image.value)
})

async function firstEvent(response: Response) {
  const reader = response.body!.pipeThrough(new TextDecoderStream()).getReader()
  let text = ''
  try {
    while (!text.includes('\n\n')) {
      const chunk = await reader.read()
      if (chunk.done) break
      text += chunk.value
    }
    return text.split('\n\n')[0]
  } finally { void reader.cancel().catch(()=>{}) }
}

onMounted(async ()=>{
  dialog.value?.showModal()
  const start = performance.now()
  const {method,url,body,webhookTimeout} = props.request
  timer = window.setTimeout(()=>controller.abort(),webhookTimeout ? (webhookTimeout+5)*1000 : 20000)
  try {
    const response = await fetch(url, {
      method, body, mode:'same-origin', redirect:'error',cache:'no-store',signal:controller.signal,
      headers:body === undefined ? {} : {'Content-Type':webhookTimeout ? 'text/plain; charset=utf-8':'application/json'}
    })
    status.value = response.status
    failed.value = !response.ok
    const type = response.headers.get('Content-Type') || ''
    if (type.startsWith('text/event-stream')) {
      stream.value = true
      output.value = await firstEvent(response)
    } else if (type.startsWith('image/')) {
      const blob = await response.blob()
      if (!controller.signal.aborted) image.value = URL.createObjectURL(blob)
    } else {
      const text = await response.text()
      output.value = text || '响应正文为空'
      if (type.includes('json') && text) {
        try {
          const data = JSON.parse(text)
          output.value = JSON.stringify(data,null,2)
          if (response.ok && new URL(url).pathname === '/api/volume/outputs/all' && Array.isArray(data)) {
            devices.value = data
          }
        } catch { /* preserve raw response */ }
      }
    }
  } catch {
    failed.value = true
    output.value = controller.signal.aborted ? '请求超时，未能确认结果' : '请求中断，未能确认结果'
  } finally {
    clearTimeout(timer)
    pending.value = false
    elapsed.value = Math.round(performance.now()-start)
  }
})
</script>
<template>
  <dialog ref="dialog" aria-label="测试结果" @cancel.prevent="close" @click.self="close">
    <section>
      <div class="top"><strong>{{ request.title }}</strong><button autofocus aria-label="关闭测试结果" @click="close"><X :size="19"/></button></div>
      <code>{{ request.method }} {{ request.url }}</code>
      <div role="status" :class="{failed}">
        <LoaderCircle v-if="pending" class="spinner" :size="18"/>
        <CircleAlert v-else-if="failed" :size="18"/><CheckCircle2 v-else :size="18"/>
        {{ pending?'正在测试…':status?'HTTP '+status:'请求失败' }}
        <small v-if="!pending">{{ elapsed }} ms{{ stream?' · 首条事件':'' }}</small>
      </div>
      <img v-if="image" :src="image" alt="接口返回的封面">
      <template v-else-if="devices">
        <p v-if="!devices.length">当前没有在线输出设备</p>
        <div v-for="device in devices" :key="device.id" class="output-row">
          <div>
            <b>{{ device.name }}</b>
            <small v-if="device.current"> · 当前</small><small v-if="device.hidden"> · 已隐藏</small>
            <small v-if="device.name!==device.systemName" class="original">{{ device.systemName }}</small>
            <code>{{ device.id }}</code>
          </div>
          <button @click="copyID(device.id)" aria-live="polite"><Copy :size="15"/>
            {{ copied===device.id?'已复制':manual===device.id?'请手动复制':'复制 ID' }}
          </button>
        </div>
        <details><summary>原始 JSON</summary><pre>{{ output }}</pre></details>
      </template>
      <pre v-else-if="output">{{ output }}</pre>
      <small v-if="pending && request.method==='POST'">关闭窗口不会撤销已发送的命令</small>
    </section>
  </dialog>
</template>
<style scoped>
.output-row {display:flex;align-items:center;gap:8px;padding:12px 0;border-top:1px solid var(--stroke)}
.output-row .original,.output-row code {display:block;margin-top:3px}
.output-row code {user-select:all;font-family:ui-monospace,monospace}
.output-row button {width:auto;padding:0 9px;border-radius:11px;font-size:13px;color:var(--tint);min-height:42px}
summary {cursor:pointer;font-size:13px;color:var(--muted);padding:8px 0}
dialog {background:var(--selected);color:var(--text);border:0;border-radius:24px;box-shadow:0 18px 60px #14142a33;width:min(540px,94vw);padding:0;max-height:88dvh}
dialog::backdrop {background:#11152c54;backdrop-filter:blur(5px)}
section {padding:16px 19px 20px;overflow-wrap:anywhere}
.top,[role=status]{display:flex;align-items:center;gap:8px}
strong {font-size:18px}
button {margin-left:auto;background:var(--inset);width:36px;height:36px;border-radius:50%;flex:none}
code,small {color:var(--muted);font-size:12px}
[role=status]{margin:14px 0 9px;font-weight:600;color:var(--tint)}
[role=status].failed {color:#e45755}
pre {white-space:pre-wrap;overflow-wrap:anywhere;background:var(--inset);margin:0;max-height:54dvh;overflow:auto;border-radius:13px;padding:13px;font:13px/1.55 ui-monospace,monospace;user-select:text}
img {display:block;max-width:100%;max-height:52dvh;border-radius:14px;margin:auto}
@media(prefers-reduced-motion:no-preference){
  dialog[open]{animation:appear .24s cubic-bezier(.18,.85,.24,1)}
  dialog[open]::backdrop {animation:fade .2s ease-out}
  .spinner {animation:turn .8s linear infinite}
  @keyframes appear {from {opacity:0;transform:translateY(24px) scale(.95)}}
  @keyframes fade {from {opacity:0}}
  @keyframes turn {to {transform:rotate(360deg)}}
}
</style>
