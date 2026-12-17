<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { ChevronDown } from '@lucide/vue'
import { type Webhook } from './api'
import { curlCommand } from './curl'
import CurlPreview from './CurlPreview.vue'

const props = defineProps<{ script: Webhook; expanded: boolean; loading: boolean }>()
defineEmits<{ toggle: [] }>()

const title = computed(() => props.script.form?.title || props.script.path.split('/').at(-1) || props.script.path)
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
const missing = computed(() => (body.value?.required && !text.value.trim()) ||
  fields.value.some(field => field.required && !values[field.name]?.trim()))
const buttons = computed(() => props.script.form?.buttons)
const previewIndex = ref(0)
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
watch(buttons, () => { previewIndex.value = 0 })

const testRequest = computed(()=>{
  const url = new URL(previewUrl.value)
  for (const {name} of fields.value) if (values[name]) url.searchParams.set(name,values[name])
  return {title:title.value, method:'POST', url:url.href, body:body.value ? text.value : '', webhookTimeout:props.script.timeout}
})
</script>
<template>
  <div class="hook" :class="{ expanded }">
    <button class="summary" :aria-expanded="expanded" @click="$emit('toggle')">
      <b>POST</b>
      <span class="name">{{ title }}<code>{{ script.path }}</code></span>
      <ChevronDown class="chevron" :size="16"/>
    </button>
    <div v-if="expanded" class="editor">
      <label v-if="body">
        <span>{{ body.label }}<small v-if="!body.required">可选</small></span>
        <textarea v-model="text" :required="body.required" rows="3" placeholder="输入文本…"></textarea>
      </label>
      <label v-for="field in fields" :key="field.name">
        <span>{{ field.label }}<small v-if="!field.required">可选</small></span>
        <input v-model="values[field.name]" :required="field.required" autocomplete="off">
      </label>
      <div v-if="buttons" class="presets" role="group" aria-label="预设参数">
        <button v-for="(button,i) in buttons" :key="i" :aria-pressed="previewIndex===i" @click="previewIndex=i">{{ button.label }}</button>
      </div>
      <CurlPreview :command="command" :request="testRequest" :disabled="loading || !!missing"/>
    </div>
  </div>
</template>
<style scoped>
.hook + .hook {border-top:1px solid var(--stroke)}
.summary {width:100%;text-align:left;padding:11px 14px;gap:10px}
.summary b {font:600 12px ui-monospace,monospace;color:var(--tint);width:36px;flex:none}
.name {flex:1;min-width:0;overflow-wrap:anywhere}
code {display:block;font-size:12px;color:var(--muted)}
.chevron {color:var(--muted)}
.summary[aria-expanded=false] .chevron {transform:rotate(-90deg)}
.editor {display:grid;gap:12px;padding:0 14px 14px;grid-template-columns:minmax(0,1fr)}
label {display:grid;gap:5px;font-size:13px;font-weight:500;overflow-wrap:anywhere}
small {margin-left:6px;color:var(--muted)}
textarea,input {display:block;width:100%;font:inherit;font-size:16px;color:inherit;border-radius:10px;border:1px solid var(--stroke);padding:9px;background:var(--inset);resize:vertical}
.presets {display:flex;gap:6px;flex-wrap:wrap}
.presets button {flex:1;min-height:40px;min-width:44px;background:var(--inset);border-radius:10px}
.presets button[aria-pressed=true] {background:var(--tint);color:white}
@media(max-width:380px) {
  .summary {padding:11px 10px;gap:6px}
  .summary b {width:32px;font-size:11px}
  code {font-size:11px}
}
</style>
