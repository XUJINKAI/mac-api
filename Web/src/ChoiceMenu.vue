<script setup lang="ts">
import type { Component } from 'vue'
import { Check, LoaderCircle } from '@lucide/vue'
import { PopoverRoot, PopoverTrigger, PopoverPortal, PopoverContent } from 'reka-ui'

type Choice = { id:string; label:string; icon:Component; disabled?:boolean }
defineProps<{
  title:string
  options:Choice[]
  selected?:string
  pending?:string
  busy?:boolean
  message?:string
}>()
defineEmits<{select:[id:string]}>()
const open = defineModel<boolean>('open',{default:false})
</script>

<template>
  <PopoverRoot v-model:open="open">
    <PopoverTrigger as-child><slot/></PopoverTrigger>
    <PopoverPortal>
      <PopoverContent class="choice-menu" :aria-label="title" side="top" :side-offset="6" :collision-padding="12">
        <strong>{{ title }}</strong>
        <p v-if="message" role="status">{{ message }}</p>
        <button v-else v-for="option in options" :key="option.id" type="button"
          :aria-pressed="option.id === selected" :disabled="busy || !!pending || option.disabled"
          @click="$emit('select',option.id)">
          <component :is="option.icon" :size="18" aria-hidden="true"/>
          <span>{{ option.label }}{{ option.disabled?' · 不可用':'' }}</span>
          <LoaderCircle v-if="pending===option.id" :size="17"/>
          <Check v-else-if="option.id===selected" :size="18"/>
        </button>
      </PopoverContent>
    </PopoverPortal>
  </PopoverRoot>
</template>

<style>
.choice-menu {width:min(260px,90vw);padding:8px;border-radius:18px;background:var(--selected);box-shadow:0 10px 38px #15153830;border:1px solid var(--stroke);max-height:min(60dvh,var(--reka-popover-content-available-height,60dvh));overflow:auto;z-index:15}
.choice-menu strong,.choice-menu p {display:block;color:var(--muted);padding:6px 11px;font-size:13px}
.choice-menu button {display:flex;width:100%;min-height:44px;border-radius:11px;padding:7px 11px;overflow-wrap:anywhere;text-align:left}
.choice-menu button span {flex:1;min-width:0;margin-left:3px}
.choice-menu button:enabled:hover {background:var(--inset)}
.choice-menu button[aria-pressed=true]{color:var(--tint);background:color-mix(in srgb,var(--tint) 10%,transparent)}
</style>
