import assert from 'node:assert/strict'
import test from 'node:test'
import { MUSIC, PODCASTS, parseRoute, routeHash } from '../src/router.ts'

test('panel links round-trip, including a custom webhook prefix', () => {
  for (const [hash, route] of [
    ['', {}],
    ['#/music', { player: MUSIC }],
    ['#/podcasts', { player: PODCASTS }],
    ['#/player/com.example.player', { player: 'com.example.player' }],
    ['#/api', { script: '' }],
    ['#/scripts/hooks/v2/test-1', { script: '/hooks/v2/test-1' }],
  ]) {
    assert.deepEqual(parseRoute(hash), route)
    assert.equal(routeHash(route), hash)
  }
})

test('legacy scripts link opens API', () => assert.equal(routeHash(parseRoute('#/scripts')), '#/api'))

test('invalid targets fall back to the correct panel without forwarding parameters', () => {
  for (const hash of ['#/player/', '#/player/%ff', '#/player/a%2Fb', '#/unknown']) {
    assert.equal(routeHash(parseRoute(hash)), '')
  }
  for (const path of ['/', '/a/../b', '//example.com', '/x?msg=hello', '/a%2Fb']) {
    assert.equal(routeHash(parseRoute('#/scripts' + path)), '#/api')
  }
})
