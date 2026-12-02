// Passwords are exported only to the private customer sheet and cleared from the export queue after acknowledgement.
function webRegistrationRequest_(method,body){
 const p=PropertiesService.getScriptProperties(),origin=p.getProperty('CUSTOMER_API_ORIGIN'),secret=p.getProperty('CUSTOMER_SYNC_SECRET');
 if(origin!=='https://vertex-debug.vercel.app'||!secret||secret.length<32)throw new Error('顧客登録の接続設定を確認してください');
 const response=UrlFetchApp.fetch(origin+'/api/customers/web-registrations',{method:method,contentType:'application/json',headers:{'X-Customer-Sync-Secret':secret},...(body?{payload:JSON.stringify(body)}:{}),muteHttpExceptions:true});
 const data=JSON.parse(response.getContentText());
 if(response.getResponseCode()!==200||!data.ok)throw new Error('顧客登録DBとの同期に失敗しました（HTTP '+response.getResponseCode()+'）：'+(data.error||''));
 return data;
}
function syncWebRegistrations(){
 const lock=LockService.getDocumentLock();lock.waitLock(20000);
 try{
  const sheet=SpreadsheetApp.getActiveSpreadsheet().getSheetByName('顧客登録'),col=customerIdColumn_(sheet);
  const last=Math.max(5,sheet.getLastRow()),rows=sheet.getRange(5,col,last-4,6).getDisplayValues();
  webRegistrationRequest_('post',{reserveIds:rows.map(r=>r[0].trim().toLowerCase()).filter(Boolean)});
  const data=webRegistrationRequest_('get'),acked=[];
  for(const item of data.registrations){
   if(!Object.prototype.hasOwnProperty.call(item,'password'))throw new Error('パスワード転記データが不足しています。同期を再試行してください');
   const matches=rows.map((r,i)=>({r:r,row:i+5})).filter(x=>x.r[0].trim().toLowerCase()===item.userId);
   if(matches.length){
    if(matches.length!==1||matches[0].r[5]!==item.userId)throw new Error('Web登録IDと未登録の行が重複しています。確認してください');
    if(item.password!==null&&item.password!==undefined&&!matches[0].r[1])sheet.getRange(matches[0].row,col+1).setNumberFormat('@').setValue("'"+item.password);
    acked.push(item.userId);continue;
   }
   const row=Math.max(5,sheet.getLastRow()+1);
   if(row>sheet.getMaxRows())sheet.insertRowsAfter(sheet.getMaxRows(),1);
   // Formula-like names remain plain text.
   const name=/^[=+@-]/.test(item.displayName)?"'"+item.displayName:item.displayName;
   sheet.getRange(row,1).setValue(name);
   sheet.getRange(row,col,1,6).setValues([[item.userId,'',item.status,'Web登録済み',new Date(item.createdAt),item.userId]]);
   if(item.password!==null&&item.password!==undefined)sheet.getRange(row,col+1).setNumberFormat('@').setValue("'"+item.password);
   rows.push([item.userId,item.password||'',item.status,'Web登録済み','',item.userId]);
   acked.push(item.userId);
  }
  SpreadsheetApp.flush();
  if(acked.length)webRegistrationRequest_('post',{ackIds:acked,passwordExportVersion:1});
 }finally{lock.releaseLock();}
}
function webRegistrationSheetEdited(e){
 if(e&&e.range&&e.range.getSheet().getName()==='顧客登録'&&e.range.getRow()+e.range.getNumRows()>5)syncWebRegistrations();
}
function setupWebRegistrationSync(){
 syncWebRegistrations();
 const triggers=ScriptApp.getProjectTriggers();
 if(!triggers.some(t=>t.getHandlerFunction()==='syncWebRegistrations'))ScriptApp.newTrigger('syncWebRegistrations').timeBased().everyMinutes(1).create();
 if(!triggers.some(t=>t.getHandlerFunction()==='webRegistrationSheetEdited'))ScriptApp.newTrigger('webRegistrationSheetEdited').forSpreadsheet(SpreadsheetApp.getActiveSpreadsheet()).onEdit().create();
}
