<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { ChevronDown, Folder, Server, AudioLines } from '@lucide/vue'
import NativeGroup from './NativeGroup.vue'
import WebhookRow from './WebhookRow.vue'
import { request, type Webhook } from './api'
import type { Endpoint } from './endpoints'
const matches = (text:string) => text.toLowerCase().includes(props.term.trim().toLowerCase())
type Catalog = {scripts: Webhook[]; endpoints: Endpoint[]}
const nativeGroups = computed(()=>{
  const groups = new Map<string,Endpoint[]>()
  for (const item of catalog.value?.endpoints ?? []) {
    const section = item.group === '服务与状态' ? '服务 API' : '多媒体控制 API'
    if (!matches([section,item.group,item.title,item.method,item.path].join(' '))) continue
    if (!groups.has(item.group)) groups.set(item.group,[])
    groups.get(item.group)!.push(item)
  }
  return [
    { title: '服务 API', icon: Server, groups: [...groups].filter(([name])=>name==='服务与状态') },
    { title: '多媒体控制 API', icon: AudioLines, groups: [...groups].filter(([name])=>name!=='服务与状态') }
  ].filter(section=>section.groups.length)
})

const props = defineProps<{ active: boolean; expanded: string; term:string }>()
const emit = defineEmits<{ select: [path: string]; missing: [] }>()
const catalog = ref<Catalog>()
const list = ref<HTMLElement>()
const loading = ref(false)
const failed = ref(false)
const collapsed = ref(new Set<string>())
watch(() => props.term, () => {
  if (props.term.trim()) collapsed.value.clear()
})
const folderTitle = (directory: string) => directory ? 'webhook / ' + directory.replaceAll('/', ' / ') : 'webhook'
const groups = computed(() => {
  const folders = new Map<string, Webhook[]>()
  for (const script of catalog.value?.scripts ?? []) {
    if (!matches(folderTitle(script.directory)+' webhook/'+script.directory+' POST '+script.path+' '+(script.form?.title || ''))) continue
    const scripts = folders.get(script.directory)
    if (scripts) scripts.push(script)
    else folders.set(script.directory, [script])
  }
  return [...folders].sort(([a], [b]) => a.localeCompare(b))
})

function toggleFolder(directory: string, scripts: Webhook[]) {
  if (collapsed.value.delete(directory)) return
  collapsed.value.add(directory)
  if (scripts.some(script => script.path === props.expanded)) emit('select', '')
}

async function refresh() {
  if (loading.value) return
  loading.value = true
  failed.value = false
  try {
    const data = await request<Catalog>('catalog')
    catalog.value = data
    if (props.active && props.expanded && !data.scripts.some(s => s.path === props.expanded)) emit('missing')
  } catch {
    failed.value = true
  } finally { loading.value = false }
}

watch(() => props.active, active => { if (active) refresh() }, { immediate: true })
watch(() => props.expanded, path => {
  if (props.active && path && !catalog.value?.scripts.some(s => s.path === path)) refresh()
})
watch([() => props.expanded, catalog], () => {
  const selected = catalog.value?.scripts.find(script => script.path === props.expanded)
  if (selected) collapsed.value.delete(selected.directory)
})
watch([() => props.expanded, loading], () => {
  if (props.active && props.expanded && !loading.value && !failed.value) {
    list.value?.querySelector('.expanded')?.scrollIntoView({ block: 'nearest' })
  }
}, { flush: 'post' })
defineExpose({refresh,loading})
</script>

<template>
  <section class="hooks" aria-label="API 手册" ref="list">
    <p v-if="failed" role="alert">无法获取接口，请刷新重试</p>
    <p v-else-if="!catalog">正在加载…</p>
    <p v-else-if="!groups.length && !nativeGroups.length">未找到匹配的接口</p>
    <section v-for="section in nativeGroups" :key="section.title" class="panel block">
      <h2><component :is="section.icon" :size="19"/>{{ section.title }}</h2>
      <div class="rows">
        <NativeGroup v-for="[group,items] in section.groups" :key="group" :group="group" :items="items" :searching="!!term.trim()"/>
      </div>
    </section>
    <section v-for="[directory,scripts] in groups" :key="directory" class="panel block">
      <h2><button class="folder" :aria-expanded="!collapsed.has(directory)" @click="toggleFolder(directory,scripts)">
        <Folder :size="19"/>{{ folderTitle(directory) }}
        <small>{{ scripts.length }}</small><ChevronDown :size="17"/>
      </button></h2>
      <div v-show="!collapsed.has(directory)" class="rows">
        <WebhookRow v-for="script in scripts" :key="script.path" :script="script" :loading="loading"
          :expanded="expanded === script.path" @toggle="emit('select', expanded === script.path ? '' : script.path)"/>
      </div>
    </section>
  </section>
</template>
<style scoped>
.hooks {display:grid;gap:15px;grid-template-columns:minmax(0,1fr);overflow-wrap:anywhere}
.block {padding:12px 16px 16px;border-radius:23px}
h2,.folder {display:flex;justify-content:flex-start;align-items:center;gap:9px;min-height:40px;font-size:17px;font-weight:620;text-align:left}
h2>svg,.folder svg:first-child {color:var(--tint)}
.folder {width:100%}
.folder svg:last-child {margin-left:auto;color:var(--muted)}
.folder[aria-expanded=false] svg:last-child {transform:rotate(-90deg)}
small {font-size:12px;padding:2px 7px;border-radius:12px;background:var(--inset);color:var(--muted)}
.rows {margin-top:6px;background:var(--selected);border:1px solid var(--stroke);border-radius:15px}
@media(max-width:400px){.block {padding:9px 10px 11px}}
</style>
