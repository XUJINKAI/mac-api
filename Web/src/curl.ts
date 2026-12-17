type Input = { label: string; value: string; required?: boolean }

// Single-quote every argument, including literal quotes inside the user's text.
export function quote(value: string) {
  return "'" + value.replaceAll("'", "'\\''") + "'"
}

export function curlCommand(url: string, body: Input | undefined, query: (Input & { name: string })[]) {
  const empty = !body?.value && !query.some(field => field.value)
  const value = (field: Input) => field.value || '<' + field.label + '>'
  const lines = ['curl -X POST ' + quote(url)]
  for (const field of query) {
    if (empty || field.value || field.required) {
      lines.push('--url-query ' + quote(field.name + '=' + value(field)))
    }
  }
  if (body && (empty || body.value || body.required)) {
    lines.push("-H 'Content-Type: text/plain; charset=utf-8'")
    // --data-raw sends a leading @ literally instead of reading a local file.
    lines.push('--data-raw ' + quote(value(body)))
  }
  return lines.join(' \\\n  ')
}
