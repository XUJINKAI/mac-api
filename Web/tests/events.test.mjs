import test from 'node:test'
import assert from 'node:assert/strict'
import { watchState } from '../src/events.ts'

test('resume replaces the stream, ignores stale events and recovers from stalls', t => {
  t.mock.timers.enable({apis: ['setTimeout']})
  const streams = []
  globalThis.document = new EventTarget()
  globalThis.window = Object.assign(new EventTarget(), { setTimeout })
  globalThis.EventSource = class extends EventTarget {
    constructor() { super(); streams.push(this) }
    close() { this.closed = true }
    send(type = 'state') { this.dispatchEvent(new MessageEvent(type, {data:'{}'})) }
  }
  let connected = false
  const stop = watchState(() => { connected = true }, () => { connected = false })
  function visibility(hidden) {
    document.hidden = hidden
    document.dispatchEvent(new Event('visibilitychange'))
  }
  streams[0].send()
  assert.ok(connected)
  visibility(true)
  assert.ok(streams[0].closed)
  visibility(false)
  assert.equal(streams.length, 2)
  streams[0].send()
  assert.ok(!connected)
  streams[1].send()
  t.mock.timers.tick(20000)
  streams[1].send('heartbeat')
  t.mock.timers.tick(20000)
  assert.ok(connected)
  t.mock.timers.tick(15000)
  assert.ok(!connected)
  t.mock.timers.tick(350)
  assert.equal(streams.length, 3)
  streams[2].onerror()
  window.dispatchEvent(new Event('online'))
  assert.equal(streams.length, 4)
  t.mock.timers.tick(4000)
  assert.ok(streams[3].closed)
  stop()
  t.mock.timers.tick(10000)
  assert.equal(streams.length, 4)
})
