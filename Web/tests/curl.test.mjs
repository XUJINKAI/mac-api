import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import test from 'node:test'
import { curlCommand } from '../src/curl.ts'

const url = 'https://example.com/hooks/demo'

// Inspect the arguments the shell receives without running curl.
function args(command) {
  return execFileSync('/bin/sh', ['-c', 'curl() { printf "%s\\0" "$@"; }\n' + command], {
    encoding: 'utf8'
  }).split('\0').slice(0, -1)
}

test('empty inputs show their labels and an empty form needs no arguments', () => {
  assert.deepEqual(args(curlCommand(url, undefined, [])), ['-X', 'POST', url])
  const command = curlCommand(url, { label: '消息', value: '' }, [{ name: 'topic', label: '主题', value: '' }])
  assert.ok(args(command).includes('<消息>'))
  assert.ok(args(command).includes('topic=<主题>'))
})

test('body and query are literal shell arguments, even for multiline text and leading @', () => {
  const value = "@example ' $HOME \"你好\" & + %\n第二行"
  const command = curlCommand(url, { label: '正文', value }, [
    { name: 'topic', label: '主题', value: "a+b & c's" },
    { name: 'empty', label: '可选', value: '' }
  ])
  assert.deepEqual(args(command), [
    '-X', 'POST', url, '--url-query', "topic=a+b & c's", '-H', 'Content-Type: text/plain; charset=utf-8',
    '--data-raw', value
  ])
})
