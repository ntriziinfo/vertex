import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
for(const existing of [false,true])test('password sheet export preserves literal text and acknowledges after flush: '+existing,()=>{
 const events=[],writes=[],rows=existing?[['testuser','','保留','Web登録済み','','testuser']]:[['','','','','','']];
 const range=(r,c)=>({getDisplayValues:()=>rows,setValue:v=>{writes.push({r,c,v});return range(r,c)},setNumberFormat:()=>{throw Error('typed columns prohibit number formats')},setValues:v=>{writes.push({r,c,v});return range(r,c)}});
 const sheet={getLastRow:()=>5,getMaxRows:()=>100,getRange:range};
 const context=vm.createContext({LockService:{getDocumentLock:()=>({waitLock(){},releaseLock(){}})},SpreadsheetApp:{getActiveSpreadsheet:()=>({getSheetByName:()=>sheet}),flush:()=>events.push('flush')},customerIdColumn_:()=>2});
 vm.runInContext(fs.readFileSync('customer-web-registration.gs','utf8'),context);
 context.webRegistrationRequest_=(method,body)=>{if(method==='get')return {registrations:[{userId:'testuser',displayName:'検証',password:'=0012',status:'保留',createdAt:'2026-12-02'}]};if(body.ackIds){assert.equal(body.passwordExportVersion,1);assert.deepEqual(events,['flush']);events.push('ack')}return {ok:true}};
 context.syncWebRegistrations();assert(writes.some(w=>w.c===3&&w.v==="'=0012"));assert.deepEqual(events,['flush','ack']);
});
test('export acknowledgement clears transient password',()=>{const s=fs.readFileSync('api/index.mjs','utf8');assert.match(s,/exported_at:new Date\(\).toISOString\(\),registration_password:null/);assert.match(s,/body.passwordExportVersion!==1/)});

const {sanitizeCustomerSheetExport}=await import('../api/gateway.mjs');
test('private sheet export permits only row passwords on successful authorized route',()=>{const input={ok:true,token:'hidden',registrations:[{userId:'test',password:'0012',token:'hidden'}]};assert.deepEqual(sanitizeCustomerSheetExport(input,200),{ok:true,registrations:[{userId:'test',password:'0012'}]});assert.equal(sanitizeCustomerSheetExport(input,403).registrations[0].password,undefined)});
