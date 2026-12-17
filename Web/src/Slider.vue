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
watch(() => props.disabled, () => { drag.value = undefined })
</script>

<template>
  <SliderRoot class="slider" :max="max" :step="1" :disabled="disabled"
    :model-value="[drag ?? value]" @update:model-value="update"
    @value-commit="commit" @pointercancel="drag = undefined">
    <SliderTrack class="track"><SliderRange class="range" /></SliderTrack>
    <SliderThumb class="thumb" :aria-label="label" />
  </SliderRoot>
</template>
