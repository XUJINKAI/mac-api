<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { Headphones, Speaker, Smartphone, Monitor, Tv, Laptop, Bluetooth, Radio, Tablet, AudioLines, Airplay, Usb } from '@lucide/vue'
import ChoiceMenu from './ChoiceMenu.vue'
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
const options = computed(() => (devices.value || []).map(d => ({id:d.id,label:d.name,icon:icon(d.icon)})))
const message = computed(() => failed.value ? '无法读取设备，正在重试…'
  : !devices.value ? '正在读取…' : !devices.value.length ? '没有可用的输出设备' : '')
</script>

<template>
  <ChoiceMenu v-model:open="open" title="声音输出" :options="options" :selected="volume?.outputID"
    :pending="selecting" :busy="busy || !connected" :message="message" @select="select">
    <button type="button" class="device" :disabled="!connected" :aria-label="'输出设备，'+(volume?.device || '未选择')">
      <component :is="icon(volume?.icon)" :size="19" aria-hidden="true"/><span>{{ volume?.device || '输出设备' }}</span>
    </button>
  </ChoiceMenu>
</template>
