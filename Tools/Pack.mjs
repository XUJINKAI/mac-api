import { readFileSync, writeFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'

const web = {}
for (const path of readdirSync('Web/dist', { recursive: true, withFileTypes: true })) {
  if (path.isFile()) {
    const file = join(path.parentPath, path.name)
    web[file.slice('Web/dist'.length)] = readFileSync(file).toString('base64')
  }
}
if (!web['/index.html']) throw Error("Web build is missing")
const dylib = readFileSync(process.argv[2]).toString('base64')
const loader = readFileSync('Tools/Monitor.pl', 'utf8')
writeFileSync('.build/assets.json', JSON.stringify({ web, dylib, loader }))
