import type { State } from './api'

// The first event is a full snapshot. Never wait for a suspended connection
// to detect its own failure when the browser restores the page.
export function watchState(update: (state: State) => void, disconnected: () => void) {
  let source: EventSource | undefined
  let timer: number | undefined
  let retry = 350

  function stop() {
    clearTimeout(timer)
    source?.close()
    source = undefined
    disconnected()
  }
  function failed() {
    stop()
    timer = window.setTimeout(connect, retry)
    retry = Math.min(5000, retry * 2)
  }
  function connect() {
    stop()
    if (document.hidden) return
    let received = false
    const stream = source = new EventSource('/events')
    timer = window.setTimeout(failed, 4000)
    function alive() {
      clearTimeout(timer)
      timer = window.setTimeout(failed, 35000)
    }
    stream.addEventListener('state', event => {
      if (stream !== source) return
      const snapshot = JSON.parse(event.data)
      update(snapshot)
      received = true
      retry = 350
      alive()
    })
    stream.addEventListener('heartbeat', () => {
      if (stream === source && received) alive()
    })
    stream.onerror = () => { if (stream === source) failed() }
  }
  function resume() {
    retry = 350
    connect()
  }
  function restored(event: PageTransitionEvent) {
    if (event.persisted && !source) resume()
  }
  document.addEventListener('visibilitychange', resume)
  window.addEventListener('pagehide', stop)
  window.addEventListener('pageshow', restored)
  window.addEventListener('online', resume)
  connect()
  return () => {
    document.removeEventListener('visibilitychange', resume)
    window.removeEventListener('pagehide', stop)
    window.removeEventListener('pageshow', restored)
    window.removeEventListener('online', resume)
    stop()
  }
}
