import pointRate from './point-rate.cjs';
import {randomBytes, scrypt as rawScrypt, timingSafeEqual, createHash} from 'node:crypto';
import {promisify} from 'node:util';
const scrypt=promisify(rawScrypt);
export const enabled=(env=process.env)=>['store-debug','store-las-vegas','store-jag-one'].includes(env.VERTEX_STORE_ID)&&env.CUSTOMER_LOGIN_PILOT==='1';
export const customerMachine=(id,storeId='store-debug')=>({
 'store-debug':/^nova-(0[1-9]|1[0-2])$/,
 'store-jag-one':/^rising-(0[1-9]|1[0-2])$/,
 'store-las-vegas':/^jackspot-0[1-5]$/
}[storeId]?.test(String(id||''))===true);
const fail=(statusCode,message)=>Object.assign(new Error(message),{statusCode});
export function userId(value){
  if(typeof value!=='string'||!/^[-_a-zA-Z0-9]{3,32}$/.test(value))throw fail(400,'ユーザーIDは半角英数字・ハイフン・_の3〜32文字です');
  return value.toLowerCase();
}
export function password(value){
  if(typeof value!=='string'||value.length<4||value.length>128)throw fail(400,'パスワードは4〜128文字です');
  return value;
}
export async function hashPassword(value){
  const salt=randomBytes(16).toString('hex');
  return `scrypt:${salt}:${Buffer.from(await scrypt(password(value),salt,64)).toString('hex')}`;
}
export async function verifyPassword(value,encoded){
  const match=/^scrypt:([a-f0-9]{32}):([a-f0-9]{128})$/.exec(encoded||'');
  const salt=match?.[1]||'00000000000000000000000000000000';
  const actual=Buffer.from(await scrypt(value,salt,64));
  return timingSafeEqual(actual,Buffer.from(match?.[2]||'00'.repeat(64),'hex'))&&!!match;
}
export function secretMatches(a,b){const x=createHash('sha256').update(String(a||'')).digest(),y=createHash('sha256').update(String(b||'')).digest();return !!b&&timingSafeEqual(x,y);}
export function createCustomerAuth({env=process.env,repo}){
  function check(){if(!enabled(env))throw fail(404,'not found');}
  return {
    async register(body,ip='unknown'){
      check();if(env.CUSTOMER_SELF_REGISTER!=='1')throw fail(404,'新規登録は準備中です');
      const key=createHash('sha256').update('register-ip:'+ip).digest('hex');
      if(!await repo.consume(key,10))throw fail(429,'登録の試行回数が多いため、15分後に再度お試しください');
      const id=userId(body.userId),pass=password(body.password),name=typeof body.displayName==='string'?body.displayName.trim():'';
      if(!name||name.length>100||/[\u0000-\u001f\u007f]/.test(name))throw fail(400,'名前を1〜100文字で入力してください');
      const result=await repo.register({userId:id,passwordHash:await hashPassword(pass),displayName:name,exportPassword:pass});
      if(!result?.ok)throw fail(result?.error==='duplicate'?409:400,result?.error==='duplicate'?'このユーザーIDは登録済みです。別のIDを入力してください。':'登録内容を確認してください');
      return {ok:true,userId:id};
    },
    async sync(body,secret){
      check();
      if(!secretMatches(secret,env.CUSTOMER_SYNC_SECRET)||String(env.CUSTOMER_SYNC_SECRET||'').length<32)throw fail(403,'登録権限がありません');
      if(env.VERTEX_STORE_ID!=='store-debug')throw fail(403,'顧客登録は共通の登録画面から行ってください');
      const id=userId(body.userId);
      if(!['有効','停止'].includes(body.status))throw fail(400,'状態は有効または停止にしてください');
      const existing=await repo.find(id);
      if(existing&&await repo.webRegistration?.(id)&&body.registeredUserId!==id)throw fail(409,'このIDはWeb登録済みです。登録済みの行から更新してください');
      if(!existing&&!body.password)throw fail(400,'初回登録にはパスワードが必要です');
      const hash=body.password?await hashPassword(body.password):existing.password_hash;
      const displayName=body.displayName===undefined?String(existing?.display_name||''):String(body.displayName||'').trim();
      if(displayName.length>100)throw fail(400,'名前は100文字以内にしてください');
      await repo.save({user_id:id,password_hash:hash,enabled:body.status==='有効',display_name:displayName});
      return {ok:true,userId:id};
    },
    async start(body,ip='unknown'){
      check();
      // Durable counters are shared across serverless instances; no passwords in keys/logs.
      const rawId=String(body.userId||'').toLowerCase().slice(0,128);
      const keys=[['ip',ip,80],['id',rawId,15]];
      for(const [kind,value,limit] of keys){
        const key=createHash('sha256').update(kind+':'+value).digest('hex');
        if(!await repo.consume(key,limit))throw fail(429,'試行回数が多いため、15分後に再度お試しください');
      }
      const id=userId(body.userId),pass=password(body.password);
      if(!customerMachine(body.requestedMachineId,env.VERTEX_STORE_ID))throw fail(400,'台選びから遊技台を選択してください');
      const account=await repo.find(id);
      const valid=await verifyPassword(pass,account?.password_hash);
      if(!valid||!account?.enabled)throw fail(403,'ユーザーIDまたはパスワードを確認してください');
      if(body.checkSpeedOnly===true)return {ok:true,superSpeedAllowed:env.VERTEX_STORE_ID==='store-debug'&&await repo.speedAccess(id)};
      // Reservation is transactional: same user resumes, another user's seat is never taken.
      if(body.superSpeedAllowed!==undefined&&typeof body.superSpeedAllowed!=='boolean')throw fail(400,'超ハイスピードの選択が不正です');
      return repo.claim({userId:id,machineId:body.requestedMachineId,passwordHash:account.password_hash,superSpeedAllowed:env.VERTEX_STORE_ID==='store-debug'&&body.superSpeedAllowed===true,pointRate:env.VERTEX_STORE_ID==='store-debug'?pointRate.validate(body.pointRate??2000):undefined});
    }
  };
}
