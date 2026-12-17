export type Endpoint = {group:string; title:string; method:string; path:string; body?:string; hint?:string}

export type TestRequest = {
  title: string
  url: string
  method: string
  body?: string
  webhookTimeout?: number
}
