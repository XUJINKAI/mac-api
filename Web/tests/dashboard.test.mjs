import test from 'node:test'
import assert from 'node:assert/strict'
import {panels,inputs,bind} from '../src/dashboard.ts'

const hook = {path:'/run',directory:'tools',parameters:['arg'],form:{title:'Run',buttons:[{label:'1',query:{arg:'1'}}]}}
test('fallback only contains unused visible scripts',()=>{
  const scripts = [hook,{path:'/notify'},{path:'/private'},{path:'/extra'}]
  const dashboard = {panels:[{title:'Test',children:[{children:[{script:'/run'}]},{targets:[{action:{path:'/notify'}}]}]}],hidden:['/private']}
  assert.deepEqual(panels({scripts,dashboard})[1].children,[{script:'/extra'}])
  assert.equal(panels({scripts:[hook]})[0].title,'tools')
  assert.deepEqual(inputs(hook),[])
  assert.equal(bind(hook,{path:'/run'},{},hook.form.buttons[0]).query.get('arg'),'1')
})
test('bindings are literal and constrained to registered parameters',()=>{
  const action = {path:'/run',body:'$message',query:{arg:'$target'}}
  const result = bind(hook,action,{message:'$target',target:'a&b'})
  assert.equal(result.body,'$target')
  assert.equal(result.query.toString(),'arg=a%26b')
  assert.throws(()=>bind(hook,{path:'https://invalid'},{ }))
  assert.throws(()=>bind(hook,{path:'/run',query:{bad:'1'}},{}))
  assert.throws(()=>bind(hook,action,{}))
})
