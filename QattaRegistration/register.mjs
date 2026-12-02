// Read-only account inspection. Credentials remain in GitHub Actions secrets.
import { createPrivateKey, sign } from 'node:crypto';
import { writeFileSync } from 'node:fs';
const required=['ASC_PRIVATE_KEY_BASE64','ASC_KEY_ID','ASC_ISSUER_ID'];
const present=Object.fromEntries(required.map(k=>[k,Boolean(process.env[k])]));
if(Object.values(present).some(x=>!x)) {
  writeFileSync('QattaRelease/status.json',JSON.stringify({configured:false,present}));
  throw new Error('Existing Apple API configuration is incomplete');
}
const key=createPrivateKey(Buffer.from(process.env.ASC_PRIVATE_KEY_BASE64,'base64'));
const enc=x=>Buffer.from(JSON.stringify(x)).toString('base64url');
const now=Math.floor(Date.now()/1000);
const input=enc({alg:'ES256',kid:process.env.ASC_KEY_ID,typ:'JWT'})+'.'+enc({iss:process.env.ASC_ISSUER_ID,iat:now,exp:now+600,aud:'appstoreconnect-v1'});
const jwt=input+'.'+sign('sha256',Buffer.from(input),{key,dsaEncoding:'ieee-p1363'}).toString('base64url');
async function get(path){
 const r=await fetch('https://api.appstoreconnect.apple.com/v1/'+path,{headers:{Authorization:'Bearer '+jwt}});
 if(!r.ok)throw Error('Apple status request failed with HTTP '+r.status);
 return r.json();
}
const bundle='com.daftargroup.daftarQatta';
let ids=await get('bundleIds?'+new URLSearchParams({'filter[identifier]':bundle,limit:'10'}));
if(!ids.data.length){
 const r=await fetch('https://api.appstoreconnect.apple.com/v1/bundleIds',{method:'POST',headers:{Authorization:'Bearer '+jwt,'Content-Type':'application/json'},body:JSON.stringify({data:{type:'bundleIds',attributes:{name:'Qatta',identifier:bundle,platform:'IOS'}}})});
 if(!r.ok)throw Error('Register bundle ID failed with HTTP '+r.status);
 ids={data:[(await r.json()).data]};
}
const result={bundleId:bundle,bundleResource:ids.data[0].id,name:ids.data[0].attributes.name};
writeFileSync('QattaRegistration/result.json',JSON.stringify(result,null,2));
console.log(JSON.stringify(result));
