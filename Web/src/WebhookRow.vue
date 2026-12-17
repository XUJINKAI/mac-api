<script setup lang="ts">
import { computed, reactive, ref, useId, watch } from 'vue'
import { CheckCircle2, ChevronDown, CircleAlert, CircleQuestionMark, LoaderCircle, Play, Terminal } from '@lucide/vue'
import { runWebhook, type Webhook, type WebhookButton } from './api'
import { curlCommand } from './curl'
import CurlPreview from './CurlPreview.vue'

const props = defineProps<{ script: Webhook; expanded: boolean; loading: boolean }>()
const emit = defineEmits<{ toggle: []; failure: [error: unknown] }>()

const title = computed(() => props.script.form?.title || props.script.path.split('/').at(-1))
const body = computed(() => props.script.form ? props.script.form.body : { label: '正文', required: false })
const fields = computed(() => {
  const { form, parameters } = props.script
  return parameters.flatMap(name => {
    if (!form) return [{ name, label: name, required: false }]
    const field = form.query?.[name]
    return field && typeof field === 'object' ? [{ name, ...field, required: !!field.required }] : []
  })
})
const text = ref('')
const values = reactive<Record<string, string>>(Object.create(null))
const running = ref(false)
const result = ref<Awaited<ReturnType<typeof runWebhook>>>()
const missing = computed(() => (body.value?.required && !text.value.trim()) ||
  fields.value.some(field => field.required && !values[field.name]?.trim()))
const showCommand = ref(false)
const commandId = useId()
const buttons = computed(() => props.script.form?.buttons)
const previewIndex = ref(0)
const submitted = ref('')
const previewUrl = computed(() => {
  const url = new URL(props.script.path, location.origin)
  const button = buttons.value?.[previewIndex.value]
  if (button) url.search = new URLSearchParams(button.query).toString()
  return url.href
})
const command = computed(() => curlCommand(
  previewUrl.value,
  body.value && { ...body.value, value: text.value },
  fields.value.map(field => ({ ...field, value: values[field.name] || '' }))
))
watch(() => props.expanded, () => { showCommand.value = false })
watch(buttons, () => { previewIndex.value = 0 })

async function execute(button?: WebhookButton) {
  if (running.value || props.loading || missing.value) return
  const params = new URLSearchParams(button?.query)
  if (button && buttons.value) previewIndex.value = buttons.value.indexOf(button)
  submitted.value = button?.label || ''
  for (const { name } of fields.value) {
    if (values[name]) params.set(name, values[name])
  }
  running.value = true
  result.value = undefined
  try {
    result.value = await runWebhook(props.script, body.value ? text.value : '', params)
    if (!result.value.ok) emit('failure', new Error('脚本执行失败 · ' + result.value.status))
  } catch (error) {
    emit('failure', error)
    result.value = { ok: false, status: 0, output: '连接中断，无法确认执行结果。' }
  } finally { running.value = false }
}
</script>

<template>
  <div class="hook" :class="{ expanded }">
    <button class="summary" :aria-expanded="expanded" @click="$emit('toggle')">
      <span class="symbol"><Terminal :size="20"/></span>
      <span class="name"><strong>{{ title }}</strong><small>{{ script.path }}</small></span>
      <LoaderCircle v-if="running" class="spin" :size="17" aria-label="执行中"/>
      <ChevronDown class="chevron" :size="18"/>
    </button>
    <div v-show="expanded" class="editor" @input="result = undefined" @keydown.esc="showCommand = false">
      <label v-if="body">
        <span>{{ body.label }}<small v-if="!body.required">可选</small></span>
        <textarea v-model="text" :required="body.required" rows="3" :disabled="running" placeholder="输入文本…"></textarea>
      </label>
      <label v-for="field in fields" :key="field.name">
        <span>{{ field.label }}<small v-if="!field.required">可选</small></span>
        <input v-model="values[field.name]" :required="field.required" :disabled="running" autocomplete="off">
      </label>
      <div class="actions" :class="{ multiple: buttons }">
        <button class="help" aria-label="查看 cURL 命令" title="cURL 命令" :aria-expanded="showCommand"
          :aria-controls="commandId" @click="showCommand = !showCommand">
          <CircleQuestionMark :size="21"/>
        </button>
        <span role="status" v-if="result" :class="{ failure: !result.ok }">
          <CheckCircle2 v-if="result.ok" :size="17"/><CircleAlert v-else :size="17"/>
          {{ submitted }}
          {{ result.ok ? '执行成功' : result.status ? '执行失败 · ' + result.status : '结果未知' }}
        </span>
        <div v-if="buttons" class="buttons" role="group" :aria-label="title" :aria-busy="running">
          <button v-for="(button, index) in buttons" :key="index" class="execute"
            :disabled="loading || running || missing" @click="execute(button)">
            {{ button.label }}
          </button>
        </div>
        <button v-else class="execute" :disabled="loading || running || missing" :aria-busy="running" @click="execute()">
          <Play v-if="!running" :size="15" fill="currentColor"/>{{ running ? '执行中…' : '执行' }}
        </button>
      </div>
      <CurlPreview v-if="showCommand" :id="commandId" :command="command">
        <select v-if="buttons" v-model="previewIndex" aria-label="预览按钮命令">
          <option v-for="(button, index) in buttons" :key="index" :value="index">{{ button.label }}</option>
        </select>
      </CurlPreview>
      <pre v-if="result?.output" tabindex="0" aria-label="脚本输出">{{ result.output }}</pre>
    </div>
  </div>
</template>

<style scoped>
.hook + .hook {border-top:1px solid var(--stroke)}
.summary {width:100%;text-align:left;padding:15px 18px;gap:12px;border-radius:15px}
.summary:hover {background:var(--inset)}
.summary:active {transform:scale(.99)}
.symbol {display:grid;place-items:center;width:38px;height:38px;flex:none;border-radius:11px;color:var(--tint);background:color-mix(in srgb,var(--tint) 10%,transparent)}
.expanded .symbol {background:var(--tint);color:white}
.name {flex:1;min-width:0;overflow-wrap:anywhere}
strong {font-size:15px;font-weight:600}
.name small {display:block;font:12px/1.45 ui-monospace,monospace;color:var(--muted);margin-top:3px}
.chevron {color:var(--muted)}
.expanded .chevron {transform:rotate(180deg);color:var(--tint)}
.editor {display:grid;gap:12px;margin-top:12px;padding:0 18px 16px;grid-template-columns:minmax(0,1fr)}
label {font-size:13px;font-weight:500;overflow-wrap:anywhere}
label small {font-size:12px;color:var(--muted);margin-left:7px}
textarea,input {display:block;width:100%;font:inherit;font-size:16px;font-weight:400;border-radius:10px;border:1px solid var(--stroke);margin-top:5px;color:inherit;background:var(--inset);padding:9px 11px;resize:vertical}
textarea:focus,input:focus {outline:2px solid var(--tint);outline-offset:-1px}
.actions,.actions span {display:flex;align-items:center;gap:6px}
.help {width:40px;height:40px;flex:none;border-radius:50%;color:var(--muted)}
.help:hover,.help[aria-expanded=true] {color:var(--tint);background:color-mix(in srgb,var(--tint) 10%,transparent)}
.actions span {font-size:13px;color:#198451}
.actions .failure {color:#d43848}
.execute {margin-left:auto;min-width:94px;min-height:40px;padding:0 16px;border-radius:11px;background:#2866de;color:white;font-size:14px;font-weight:600}
.multiple {flex-wrap:wrap}
.multiple span {order:1;width:100%}
.buttons {flex:1;min-width:0;display:grid;gap:8px;grid-template-columns:repeat(auto-fit,minmax(44px,1fr))}
.buttons .execute {min-width:0;min-height:44px;margin:0;padding:6px;font-size:16px;overflow-wrap:anywhere}
select {max-width:40%;height:34px;font:inherit;font-size:16px;color:inherit;background:var(--selected);border:1px solid var(--stroke);border-radius:8px;padding:0 8px}
pre {margin:0;padding:12px;background:var(--inset);border-radius:10px;max-height:32dvh;overflow:auto;white-space:pre-wrap;overflow-wrap:anywhere;font:13px/1.5 ui-monospace,monospace}
@media(prefers-color-scheme:dark) {
  .actions span {color:#52d496}
  .actions .failure {color:#ff8289}
}
@media(prefers-reduced-motion:no-preference) {
  .chevron {transition:transform .2s}
  .spin {animation:spin 1s linear infinite}
  @keyframes spin {to {transform:rotate(360deg)}}
}
@media(max-width:660px) {
  .summary {padding:14px;gap:10px}
  .editor {padding:0 14px 14px}
}
@media(max-width:334px) {
  .multiple {margin-inline:-7px}
}
</style>
