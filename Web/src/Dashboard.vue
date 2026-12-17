<script setup lang="ts">
import { computed, ref, shallowRef, watch } from 'vue'
import { Bell, Tv, LayoutGrid, Music, Radio, Power, Speaker, Send, Zap, House, Monitor, Play, Terminal, Star, ChevronDown } from '@lucide/vue'
import { request } from './api'
import { panels, type Dashboard } from './dashboard'
import DashboardItem from './DashboardItem.vue'

const props = defineProps<{active:boolean}>()
const emit = defineEmits<{failure:[unknown]}>()
const icons = {bell:Bell,tv:Tv,'layout-grid':LayoutGrid,music:Music,radio:Radio,power:Power,speaker:Speaker,
  send:Send,zap:Zap,house:House,monitor:Monitor,play:Play,terminal:Terminal,star:Star}
const icon = (key?:string) => key && Object.hasOwn(icons,key) ? icons[key as keyof typeof icons] : LayoutGrid
const data = shallowRef<Dashboard>({scripts:[]})
const layout = computed(()=>panels(data.value))
const scripts = computed(()=>new Map(data.value.scripts.map(s=>[s.path,s])))
const failed = ref(false)
const collapsed = ref(new Map<string,boolean>())
let busy = false
async function load() {
  if (busy) return
  busy = true
  try {
    data.value = await request<Dashboard>('dashboard')
    failed.value = false
  } catch { failed.value = true }
  finally { busy = false }
}
watch(()=>props.active, active=>{if(active) load()}, {immediate:true})
</script>

<template>
  <div v-if="failed || data.warning || layout.length" class="dashboard">
    <button v-if="failed || data.warning" class="panel notice" @click="load">{{ failed ? '无法读取面板' : data.warning }} · 重试</button>
    <section v-for="(panel,i) in layout" :key="i+panel.title" class="panel block">
      <h2><button :aria-expanded="!(collapsed.get(panel.title) ?? panel.collapsed)" @click="collapsed.set(panel.title,!(collapsed.get(panel.title) ?? panel.collapsed))">
        <component :is="icon(panel.icon)" :size="19"/>{{ panel.title }}<ChevronDown :size="17"/>
      </button></h2>
      <div v-show="!(collapsed.get(panel.title) ?? panel.collapsed)" class="items">
        <DashboardItem v-for="(item,index) in panel.children" :key="index+JSON.stringify(item)" :item="item"
          :icons="icons" :scripts="scripts" @failure="emit('failure',$event)"/>
      </div>
    </section>
  </div>
</template>

<style scoped>
.dashboard {margin-top:16px;display:grid;gap:16px;grid-template-columns:repeat(auto-fit,minmax(min(100%,310px),1fr));align-items:stretch}
.block {display:flex;flex-direction:column;padding:12px 17px 17px;border-radius:23px}
.block:only-child,.notice {grid-column:1/-1}
.notice {padding:12px;color:var(--tint)}
h2 button {width:100%;justify-content:flex-start;min-height:40px;font-size:17px;font-weight:620;gap:9px}
h2 button svg:first-child {color:var(--tint)}
h2 button svg:last-child {margin-left:auto;color:var(--muted)}
h2 button[aria-expanded=false] svg:last-child {transform:rotate(-90deg)}
.items {flex:1;display:grid;align-content:start;gap:12px;margin-top:7px;grid-template-columns:minmax(0,1fr)}
.items:has(> .writing:only-child) {align-content:stretch}
.block:has([aria-expanded=false]:only-child) {align-self:start}
@media(max-width:380px){.block {padding:9px 12px 12px}}
</style>
