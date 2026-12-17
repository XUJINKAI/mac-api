<script setup lang="ts">
import { ref, watch } from 'vue'
import { Check, Headphones, LoaderCircle, Speaker, Smartphone, Monitor, Tv, Laptop, Bluetooth, Radio, Tablet, AudioLines, Airplay, Usb } from '@lucide/vue'
import { PopoverRoot, PopoverTrigger, PopoverPortal, PopoverContent } from 'reka-ui'
import { request, type State } from './api'

const icons = {
  speaker: Speaker, smartphone: Smartphone, headphones: Headphones, monitor: Monitor,
  tv: Tv, laptop: Laptop, bluetooth: Bluetooth, radio: Radio, tablet: Tablet,
  'audio-lines': AudioLines, airplay: Airplay, usb: Usb,
}
function icon(name?: string) {
  return name && Object.hasOwn(icons, name) ? icons[name as keyof typeof icons] : Headphones
}
type Output = {id:string; name:string; icon?:string}
const props = defineProps<{volume:State['volume']; connected:boolean; busy:boolean}>()
const emit = defineEmits<{failure:[unknown]; switching:[boolean]}>()
const open = ref(false)
const devices = ref<Output[]>()
const selecting = ref('')
const failed = ref(false)
watch([open, () => props.volume?.outputID], ([visible], _, cleanup)=>{
  if (!visible) return
  let cancelled = false
  let timer: number | undefined
  cleanup(()=>{cancelled=true; clearTimeout(timer)})
  devices.value = undefined
  failed.value = false
  async function refresh() {
    try {
      const outputs = await request<Output[]>('volume/outputs')
      if (cancelled) return
      devices.value = outputs
      failed.value = false
    } catch { if (!cancelled) failed.value = true }
    if (!cancelled) timer = window.setTimeout(refresh,2000)
  }
  refresh()
})
async function select(id:string) {
  if (selecting.value || props.busy) return
  if (id===props.volume?.outputID) { open.value=false; return }
  selecting.value=id
  emit('switching',true)
  try {
    await request('volume/output',{id})
    open.value=false
  } catch(e) { emit('failure', e) }
  finally { selecting.value='';emit('switching',false) }
}
</script>

<template>
  <PopoverRoot v-model:open="open">
    <PopoverTrigger class="device" :disabled="!connected" :aria-label="'输出设备，'+(volume?.device || '未选择')">
      <component :is="icon(volume?.icon)" :size="19" aria-hidden="true"/><span>{{ volume?.device || '输出设备' }}</span>
    </PopoverTrigger>
    <PopoverPortal>
      <PopoverContent class="outputs" aria-label="选择输出设备" side="top" :side-offset="6" :collision-padding="12">
        <strong>声音输出</strong>
        <p v-if="failed">无法读取设备，正在重试…</p>
        <p v-else-if="!devices">正在读取…</p>
        <p v-else-if="!devices.length">没有可用的输出设备</p>
        <button v-else v-for="d in devices" :key="d.id" :aria-pressed="d.id===volume?.outputID"
          :disabled="!!selecting || busy || !connected" @click="select(d.id)">
          <component :is="icon(d.icon)" :size="18" aria-hidden="true"/><span>{{ d.name }}</span>
          <LoaderCircle v-if="selecting===d.id" :size="17"/>
          <Check v-else-if="d.id===volume?.outputID" :size="18"/>
        </button>
      </PopoverContent>
    </PopoverPortal>
  </PopoverRoot>
</template>
<style>
.outputs {width:min(260px,90vw);padding:8px;border-radius:18px;background:var(--selected);box-shadow:0 10px 38px #15153830;border:1px solid var(--stroke);max-height:60dvh;overflow:auto;z-index:15}
.outputs strong,.outputs p {display:block;color:var(--muted);padding:6px 11px;font-size:13px}
.outputs button {display:flex;width:100%;justify-content:space-between;min-height:44px;border-radius:11px;padding:7px 11px;overflow-wrap:anywhere;text-align:left}
.outputs button span {flex:1;min-width:0;margin-left:3px}
.outputs button:hover {background:var(--inset)}
.outputs button[aria-pressed=true]{color:var(--tint);background:color-mix(in srgb,var(--tint) 10%,transparent)}
</style>
