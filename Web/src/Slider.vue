<script setup lang="ts">
import { ref, watch } from 'vue'
import { SliderRoot, SliderTrack, SliderRange, SliderThumb } from 'reka-ui'

const props = defineProps<{ value: number; max: number; label: string; disabled?: boolean; live?: boolean }>()
const emit = defineEmits<{ commit: [number] }>()
const drag = ref<number>()
function update(values?: number[]) {
  if (props.live) {
    if (values?.length) emit('commit', values[0])
  } else drag.value = values?.[0]
}
function commit(values?: number[]) {
  if (props.live) return
  drag.value = undefined
  if (values?.length) emit('commit', values[0])
}
// Reka updates on pointerdown. For touch, wait until the user commits to a horizontal drag.
let touch: { id: number; x: number; y: number; last?: number } | undefined
function cancelDrag() {
  touch = undefined
  drag.value = undefined
}
function handleTouch(event: PointerEvent) {
  if (event.pointerType !== 'touch') return
  event.stopImmediatePropagation()
  const slider = event.currentTarget as HTMLElement
  if (event.type === 'pointerdown') {
    if (!event.isPrimary || props.disabled) return cancelDrag()
    slider.setPointerCapture(event.pointerId)
    touch = { id: event.pointerId, x: event.clientX, y: event.clientY }
    return
  }
  if (!touch || touch.id !== event.pointerId) return
  if (event.type === 'pointerup') {
    if (touch.last !== undefined) commit([touch.last])
    return cancelDrag()
  }
  if (event.type !== 'pointermove') return cancelDrag()
  if (touch.last === undefined) {
    const dx = Math.abs(event.clientX - touch.x)
    const dy = Math.abs(event.clientY - touch.y)
    if (Math.max(dx, dy) < 10) return
    if (dx < dy * 1.5) return cancelDrag()
  }
  const { left, width } = slider.getBoundingClientRect()
  const value = Math.round(Math.max(0, Math.min(1, (event.clientX - left) / width)) * props.max)
  if (value !== touch.last) {
    touch.last = value
    update([value])
  }
}
watch(() => props.disabled, cancelDrag)
</script>

<template>
  <SliderRoot class="slider" :max="max" :step="1" :disabled="disabled"
    :model-value="[drag ?? value]" @update:model-value="update"
    @value-commit="commit" @pointerdown.capture="handleTouch" @pointermove.capture="handleTouch"
    @pointerup.capture="handleTouch" @lostpointercapture.capture="handleTouch"
    @pointercancel.capture="handleTouch" @pointercancel="cancelDrag">
    <SliderTrack class="track"><SliderRange class="range" /></SliderTrack>
    <SliderThumb class="thumb" :aria-label="label" />
  </SliderRoot>
</template>
