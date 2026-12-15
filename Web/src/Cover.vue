<template>
  <svg viewBox="0 0 360 360" role="img" aria-label="暮色中的海岸">
    <defs>
      <linearGradient id="sky" x2=".24" y2="1">
        <stop stop-color="#232975"/><stop offset=".41" stop-color="#a982c4"/>
        <stop offset=".71" stop-color="#f6ac93"/><stop offset="1" stop-color="#faddaa"/>
      </linearGradient>
      <linearGradient id="water" x2=".07" y2="1">
        <stop stop-color="#ffb295"/><stop offset=".44" stop-color="#9566aa"/><stop offset="1" stop-color="#28275b"/>
      </linearGradient>
      <linearGradient id="hill" x2=".5" y2=".7"><stop stop-color="#7e65b5"/><stop offset="1" stop-color="#363272"/></linearGradient>
      <filter id="grain"><feTurbulence type="fractalNoise" baseFrequency=".65" numOctaves="3" stitchTiles="stitch"/></filter>
    </defs>
    <rect width="360" height="360" fill="url(#sky)"/>
    <g fill="#fff" opacity=".8">
      <circle v-for="i in 64" :key="i" :cx="(i * 177.47 + i*i) % 360" :cy="(i * i * 2.89) % 122" :r=".25 + (i % 5)*.12" />
    </g>
    <path d="M65 96l109 -42 -99 42Z" fill="#ffd7cf" opacity=".5"/>
    <circle cx="228" cy="176" r="49" fill="#fff1c3"/>
    <path d="M0 214L112 167 154 184 229 219 360 150V260H0" fill="#af719e"/>
    <path d="M360 144Q311 160 265 190T123 237H360Z" fill="#825990"/>
    <path d="M0 134Q44 150 94 192T223 233V269H0Z" fill="url(#hill)"/>
    <rect y="232" width="360" height="128" fill="url(#water)"/>
    <g stroke="#ffe3bc" stroke-linecap="round">
      <path v-for="i in 34" :key="i" :d="'M'+(227+Math.sin(i*21)*i*1.1)+' '+(232+i*2.6)+'h'+(Math.cos(i)*23)" :opacity="1-i/36" :stroke-width="1+(i%3)*.6"/>
    </g>
    <path d="M360 180Q333 204 302 211L255 230 238 236 360 245Z" fill="#40306e"/>
    <path d="M0 174Q72 214 102 222T185 254L0 262Z" fill="#28255b"/>
    <path d="M360 238Q330 256 279 267T143 325L59 360H360Z" fill="#282154"/>
    <path d="M0 248Q42 277 110 301T245 360H0Z" fill="#191841"/>
    <rect width="360" height="360" opacity=".12" filter="url(#grain)" style="mix-blend-mode:soft-light"/>
  </svg>
</template>
