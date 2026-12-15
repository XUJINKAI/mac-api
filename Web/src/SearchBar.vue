<script setup lang="ts">
import { ListMusic, Search } from '@lucide/vue'

const term = defineModel<string>({ required: true })
defineProps<{ music: boolean; playlistsOpen?: boolean; searching?: 'search' | 'playlists' }>()
const emit = defineEmits<{ search: []; playlists: [] }>()
</script>

<template>
  <form @submit.prevent="emit('search')">
    <label>
      <Search :size="18"/>
      <input type="search" enterkeyhint="search" v-model="term" aria-label="搜索" maxlength="120"
        :placeholder="music ? '搜索音乐资料库' : '搜索播客节目'" />
    </label>
    <button :disabled="!term.trim()" :aria-busy="searching === 'search'">搜索</button>
    <button v-if="music" type="button" class="playlists" :aria-expanded="playlistsOpen"
      :aria-busy="searching === 'playlists'" @click="emit('playlists')">
      <ListMusic :size="18"/>歌单
    </button>
  </form>
</template>
