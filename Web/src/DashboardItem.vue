<script setup lang="ts">
import { computed, reactive, ref, watch, type Component } from 'vue'
import { ArrowUp, ChevronDown, Send, LoaderCircle, ChevronRight, X, Terminal } from '@lucide/vue'
import ChoiceMenu from './ChoiceMenu.vue'
import { bind, inputs, type Item } from './dashboard'
import { runWebhook, type Webhook, type WebhookButton } from './api'

const props = defineProps<{item:Item; scripts:Map<string,Webhook>; icons:Record<string,Component>}>()
const emit = defineEmits<{failure:[unknown]}>()
const item = props.item
const index = ref(0)
const choosing = ref(false)
const targets = computed(() => (item.targets || []).map((target,i) => ({
  id:String(i), label:target.label, disabled:!props.scripts.has(target.action.path),
  icon:target.icon && Object.hasOwn(props.icons,target.icon) ? props.icons[target.icon] : Send,
})))
function chooseTarget(id:string) {
  index.value = Number(id)
  choosing.value = false
}
const action = computed(()=>item.targets?.[index.value]?.action ?? item.action ?? {path:item.script || ''})
const script = computed(()=>props.scripts.get(action.value.path))
const name = computed(()=>item.label || script.value?.form?.title || action.value.path.split('/').pop())
const options = computed(()=>item.options ?? script.value?.form?.buttons)
const fields = computed(()=>item.fields ?? (script.value ? inputs(script.value) : []))
const kind = computed(()=>{
  if (item.type && item.type !== 'auto') return item.type
  if (fields.value.length) return 'form'
  return options.value?.length ? 'buttons' : 'button'
})
const colors:Record<string,string> = {pink:'#e13f73',orange:'#eb7819',purple:'#9052d8',green:'#18a16a',blue:'#2875ec',red:'#e13e42'}
const glyph = item.icon && Object.hasOwn(props.icons,item.icon) ? props.icons[item.icon] : Terminal
const values = reactive<Record<string,string>>(Object.create(null))
watch(fields, list=>{
  for (const key of Object.keys(values)) if (!list.some(f=>f.name===key)) delete values[key]
  for (const f of list) values[f.name] ??= f.default ?? ''
}, {immediate:true})
const running = ref(false)
const draft = ref('')
const sheet = ref<HTMLDialogElement>()
const advanced = ref(false)
const inline = item.presentation === 'inline'
const collapsible = item.presentation === 'collapse'
const expanded = ref(false)
function openForm() {
  if (collapsible) expanded.value = !expanded.value
  else sheet.value?.showModal()
}
const incomplete = computed(()=>fields.value.some(f=>f.required && !values[f.name]?.trim()))
async function execute(option?:WebhookButton) {
  const hook = script.value
  if (!hook || running.value || (item.confirm && !window.confirm(item.confirm))) return
  running.value = true
  try {
    const data = bind(hook,action.value,kind.value==='form' ? values : {},option)
    const response = await runWebhook(hook,kind.value==='composer'?draft.value:data.body,data.query)
    if (!response.ok) throw Error('脚本执行失败 · '+response.status)
    sheet.value?.close?.()
  } catch(e) {
    emit('failure',e)
  } finally { running.value=false }
}
</script>

<template>
  <hr v-if="kind==='divider'">
  <component v-else-if="item.children" :is="kind==='group'?'details':'div'">
    <summary v-if="kind==='group'">{{ item.label }}</summary>
    <div class="layout" :class="kind" :style="{'--cols':item.columns || 2}">
      <DashboardItem v-for="(child,i) in item.children" :key="i" :item="child" :scripts="scripts" :icons="icons"
        @failure="emit('failure',$event)"/>
    </div>
  </component>
  <div v-else :class="{control:true, writing:kind==='composer'}">
    <div v-if="kind==='composer'" class="composer">
      <textarea v-model="draft" :placeholder="item.placeholder || '输入消息…'" :aria-label="item.placeholder || '消息'" rows="3" :disabled="running"
        @keydown.meta.enter.prevent="draft.trim() && execute()" @keydown.ctrl.enter.prevent="draft.trim() && execute()"/>
      <div class="bottom">
        <ChoiceMenu v-model:open="choosing" title="发送目标" :options="targets" :selected="String(index)"
          :busy="running" @select="chooseTarget">
          <button type="button" class="target" :aria-label="'发送目标，'+targets[index].label" :disabled="running">
            <component :is="targets[index].icon" :size="16" aria-hidden="true"/>
            <span>{{ targets[index].label }}{{ targets[index].disabled?' · 不可用':'' }}</span>
            <ChevronDown :size="15" aria-hidden="true"/>
          </button>
        </ChoiceMenu>
        <button class="send" :disabled="!script || running || !draft.trim()" aria-label="发送" @click="draft.trim() && execute()">
          <LoaderCircle v-if="running" class="spin"/><ArrowUp v-else/>
        </button>
      </div>
    </div>
    <button v-else-if="!script" class="tile" disabled>{{ name }} · 不可用</button>
    <div v-else-if="kind==='buttons'" class="choices">
      <span>{{ name }}</span>
      <button v-for="o in options" :key="o.label" :disabled="running" @click="execute(o)">
        {{ o.label }}
      </button>
    </div>
    <template v-else>
      <button v-if="kind!=='form' || !inline" class="tile" :disabled="running" :style="{'--color':colors[item.color || 'blue']}"
        @click="kind==='form'?openForm():execute()">
        <span class="badge"><LoaderCircle v-if="running" class="spin" :size="18"/><component v-else :is="glyph" :size="18"/></span>
        {{ name }}<ChevronRight v-if="kind==='form'" :size="16"/>
      </button>
      <component v-if="kind==='form' && (!collapsible || expanded)" :is="inline || collapsible?'div':'dialog'" ref="sheet" class="sheet" :aria-label="name">
        <div class="bottom"><strong>{{ name }}</strong><button v-if="!inline && !collapsible" aria-label="关闭" @click="sheet?.close()"><X :size="18"/></button></div>
        <label v-for="f in fields" v-show="!f.advanced || advanced || f.required" :key="f.name">
          {{ f.label }}{{ f.required?' *':'' }}
          <textarea v-if="f.type==='textarea'" v-model="values[f.name]" :disabled="running"/>
          <select v-else-if="f.type==='select'" v-model="values[f.name]" :disabled="running">
            <option value="">请选择</option><option v-for="o in f.options" :key="o.value" :value="o.value">{{ o.label }}</option>
          </select>
          <input v-else :type="f.type" :value="values[f.name]" :disabled="running" @input="values[f.name]=($event.target as HTMLInputElement).value">
        </label>
        <button v-if="fields.some(f=>f.advanced && !f.required)" @click="advanced=!advanced">{{ advanced?'收起':'更多选项' }}</button>
        <div class="choices">
          <button v-for="o in options" :key="o.label" :disabled="running || incomplete" @click="execute(o)">{{ o.label }}</button>
          <button v-if="!options?.length" class="primary" :disabled="running || incomplete" @click="execute()">{{ running?'执行中…':item.submit || '执行' }}</button>
        </div>
      </component>
    </template>
  </div>
</template>

<style scoped>
.layout {display:grid;gap:9px;grid-template-columns:minmax(0,1fr)}
.grid {grid-template-columns:repeat(var(--cols),minmax(0,1fr))}
.row,.bottom,.choices {display:flex;align-items:center;gap:7px;flex-wrap:wrap}
.control, .layout>* {min-width:0;overflow-wrap:anywhere}
.row>* {flex:1 1 90px}
.tile,.choices button,.composer {background:var(--selected);border-radius:15px;box-shadow:0 1px 4px #18224a0b,inset 0 0 0 1px var(--stroke)}
.tile {width:100%;min-height:56px;justify-content:flex-start;padding:10px;text-align:left;font-weight:550;gap:9px;font-size:14px;height:100%}
.tile:has(+ .sheet) {height:auto}
.badge {background:var(--color,var(--tint));color:white;display:grid;place-items:center;border-radius:10px;width:31px;height:31px;flex:none}
.tile>svg {color:var(--muted);margin-left:auto}
.choices button {flex:1 1 40px;min-height:43px;font-weight:550;border-radius:12px}
.choices span {font-size:14px;padding:0 5px;color:var(--muted)}
.writing {display:flex;flex-direction:column}.composer {flex:1;padding:12px;display:flex;flex-direction:column;gap:10px}
.composer:focus-within {box-shadow:0 0 0 2px var(--tint)}
textarea,select,input {font:inherit;color:inherit;background:var(--inset);border:0;padding:10px;border-radius:10px;font-size:16px;min-width:0;width:100%}
.composer textarea {flex:1;padding:3px;resize:vertical;background:none;min-height:82px;outline:none}
.bottom {justify-content:space-between}
.target {padding:0 12px;background:var(--inset);max-width:calc(100% - 52px);font-weight:550;color:var(--tint);font-size:14px;border-radius:24px;min-height:40px}
.target span {overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.send,.choices .primary {background:var(--tint);color:white}
.send {height:42px;width:42px;border-radius:50%}
.sheet {color:var(--text);background:var(--selected);padding:18px;border:none;border-radius:22px}
dialog.sheet {width:min(440px,94vw);box-shadow:var(--shadow)}
dialog::backdrop {background:#10132f55;backdrop-filter:blur(5px)}
.sheet label {display:grid;gap:6px;margin:12px 0;font-size:14px}
.sheet button {min-height:40px}
summary {padding:8px 0;color:var(--muted);font-size:13px;cursor:pointer}
hr {border:0;border-top:1px solid var(--stroke);width:100%}
.spin {animation:spin 1s linear infinite}
@keyframes spin {to {transform:rotate(360deg)}}
@media(max-width:660px){dialog.sheet{margin:auto auto 0;width:100%;max-width:100%;border-radius:22px 22px 0 0;padding-bottom:max(20px,env(safe-area-inset-bottom))}}
@media(max-width:380px){.tile{padding:8px;gap:6px;font-size:13px}.badge{width:26px;height:26px}.choices{gap:5px}}
</style>
