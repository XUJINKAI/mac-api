<script setup lang="ts">
import { ref, watch, reactive } from 'vue'
import { ChevronDown } from '@lucide/vue'
import CurlPreview from './CurlPreview.vue'
import { quote } from './curl'
import type { Endpoint } from './endpoints'
const props = defineProps<{group:string; items:Endpoint[]; searching:boolean}>()
const opened = ref(false)
const selected = ref('')
const bodies = reactive<Record<string,string>>({})
const queries = reactive<Record<string,string>>({})
watch(()=>props.searching, value=>opened.value=value, {immediate:true})
const hash = ref('')
function build(item:Endpoint) {
  const [path,query] = item.path.split('?')
  const url = new URL(path.replace('{hash}',encodeURIComponent(hash.value || '{hash}')),location.origin)
  if (query) url.searchParams.set(query.split('=')[0],queries[path] ?? query.split('=')[1])
  const body = bodies[path] ?? item.body
  const command = ['curl',path==='/events'?'-N':'',item.method==='POST'?'-X POST':'',quote(url.href),
    body ? "-H 'Content-Type: application/json' --data-raw "+quote(body):''].filter(Boolean).join(' ')
  return {command, request:{title:item.title,method:item.method,url:url.href,body:body || undefined},
    disabled:path.includes('{hash}') && !/^[a-f0-9]{64}$/.test(hash.value)}

}
</script>
<template>
  <section class="native">
    <button class="group" :aria-expanded="opened" @click="opened=!opened">{{ group }} <small>{{ items.length }}</small><ChevronDown :size="17"/></button>
    <div v-if="opened" v-for="item in items" :key="item.path" class="endpoint">
      <button class="summary" :aria-expanded="selected===item.path" @click="selected=selected===item.path?'':item.path">
        <b :class="{get:item.method==='GET'}">{{ item.method }}</b>
        <span>{{ item.title }}<code>{{ item.path }}</code></span>
        <ChevronDown :size="16"/>
      </button>
      <div v-if="selected===item.path" class="body">
        <p v-if="item.hint">{{ item.hint }}</p>
        <input v-if="item.path.includes('?')" :aria-label="item.path.split('?')[1].split('=')[0]" :value="queries[item.path.split('?')[0]] ?? item.path.split('=')[1]"
          @input="queries[item.path.split('?')[0]]=($event.target as HTMLInputElement).value">
        <input v-if="item.path.includes('{hash}')" aria-label="封面哈希" placeholder="输入封面哈希" v-model.trim="hash">
        <textarea v-if="item.method==='POST'" aria-label="JSON 请求体" :value="bodies[item.path] ?? item.body" placeholder="可留空" rows="2"
          @input="bodies[item.path]=($event.target as HTMLTextAreaElement).value"/>
        <CurlPreview v-bind="build(item)"/>
      </div>
    </div>
  </section>
</template>
<style scoped>
.native + .native {border-top:1px solid var(--stroke)}
button {width:100%;min-height:46px;justify-content:flex-start;text-align:left;padding:10px 14px;gap:10px}
.group {font-weight:600}
small,svg,p,code {color:var(--muted)}
svg {margin-left:auto}
[aria-expanded=false] svg {transform:rotate(-90deg)}
.endpoint {border-top:1px solid var(--stroke)}
b {font:600 12px ui-monospace,monospace;color:var(--tint);width:36px;flex:none}
.get {color:#159766}
span {min-width:0}
code {display:block;font-size:12px}
.body {padding:0 14px 14px;display:grid;gap:9px;grid-template-columns:minmax(0,1fr);font-size:13px}
input,textarea {color:inherit;background:var(--inset);border:1px solid var(--stroke);border-radius:10px;font:14px ui-monospace,monospace;padding:9px}
@media(max-width:380px) {
  .summary {padding:11px 10px;gap:6px}
  .summary b {width:32px;font-size:11px}
  code {font-size:11px}
}
</style>
