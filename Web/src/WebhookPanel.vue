<script setup lang="ts">
import { ref, watch } from 'vue'
import { RefreshCw, SquareTerminal } from '@lucide/vue'
import WebhookRow from './WebhookRow.vue'
import { request, type Webhook } from './api'

const props = defineProps<{ active: boolean; expanded: string }>()
const emit = defineEmits<{ select: [path: string]; missing: [] }>()
const catalog = ref<{ enabled: boolean; scripts: Webhook[] }>()
const list = ref<HTMLElement>()
const loading = ref(false)
const failed = ref(false)

async function refresh() {
  if (loading.value) return
  loading.value = true
  failed.value = false
  try {
    const data = await request<{ enabled: boolean; scripts: Webhook[] }>('webhooks')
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
watch([() => props.expanded, loading], () => {
  if (props.active && props.expanded && !loading.value && !failed.value) {
    list.value?.querySelector('.expanded')?.scrollIntoView({ block: 'nearest' })
  }
}, { flush: 'post' })
</script>

<template>
  <section class="panel hooks" aria-label="Webhook 脚本">
    <div class="hook-head">
      <h2>Webhook 脚本</h2>
      <span v-if="catalog?.enabled && !failed" class="count">{{ catalog.scripts.length }}</span>
      <button :disabled="loading" @click="refresh"><RefreshCw :size="16" :class="{ spinning: loading }"/>刷新</button>
    </div>
    <div v-if="failed || !catalog?.scripts.length" class="empty" role="status">
      <SquareTerminal :size="32" />
      <span v-if="loading">正在查找脚本…</span>
      <span v-else-if="failed">无法获取脚本，请刷新重试</span>
      <span v-else-if="!catalog?.enabled">Mac 上未启用 Webhook</span>
      <span v-else>没有可执行的脚本</span>
    </div>
    <div v-show="!failed && catalog?.scripts.length" ref="list" class="hook-list">
      <WebhookRow v-for="script in catalog?.scripts" :key="script.path" :script="script"
        :expanded="expanded === script.path" :loading="loading"
        @toggle="emit('select', expanded === script.path ? '' : script.path)" />
    </div>
  </section>
</template>

<style scoped>
.hooks {padding:16px 26px 20px}
.hook-head {display:flex;align-items:center;gap:9px;padding:0 3px 12px}
.hook-head h2 {margin:0;font-size:18px}
.count {font-size:12px;font-weight:600;color:var(--muted);background:var(--inset);border-radius:10px;padding:1px 7px}
.hook-head button {margin-left:auto;height:40px;padding:0 6px;color:var(--tint);font-size:14px}
.hook-list {background:var(--selected);border-radius:16px;border:1px solid var(--stroke)}
.empty {display:grid;place-content:center;justify-items:center;gap:12px;color:var(--muted);min-height:220px;border-top:1px solid var(--stroke)}
@media(prefers-reduced-motion:no-preference) {
  .spinning {animation:spin 1s linear infinite}
  @keyframes spin {to {transform:rotate(360deg)}}
}
@media(max-width:660px) {
  .hooks {padding:12px 14px 15px;border-radius:23px}
  .hook-head {padding-bottom:9px}
}
</style>
