// Creates only the app-scoped ID/profile needed to publish the requested Qatta app.
// Reuses the existing distribution key and certificate, and never revokes credentials.
import { createPrivateKey, sign, X509Certificate } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
const key=createPrivateKey(Buffer.from(process.env.ASC_PRIVATE_KEY_BASE64,'base64'));
const enc=x=>Buffer.from(JSON.stringify(x)).toString('base64url');
const now=Math.floor(Date.now()/1000);
const input=enc({alg:'ES256',kid:process.env.ASC_KEY_ID,typ:'JWT'})+'.'+enc({iss:process.env.ASC_ISSUER_ID,iat:now,exp:now+600,aud:'appstoreconnect-v1'});
const jwt=input+'.'+sign('sha256',Buffer.from(input),{key,dsaEncoding:'ieee-p1363'}).toString('base64url');
async function api(path,body){
 const r=await fetch('https://api.appstoreconnect.apple.com/v1/'+path,{method:body?'POST':'GET',headers:{Authorization:'Bearer '+jwt,'Content-Type':'application/json'},body:body?JSON.stringify(body):undefined});
 if(!r.ok){const e=await r.json();throw Error('Apple request '+r.status+': '+e.errors?.map(x=>x.code+' '+x.detail).join(' | '));}
 return r.json();
}
const bundle='com.daftargroup.daftarQatta';
let ids=await api('bundleIds?'+new URLSearchParams({'filter[identifier]':bundle,limit:'10'}));
let id=ids.data[0];
if(!id)id=(await api('bundleIds',{data:{type:'bundleIds',attributes:{name:'Qatta',identifier:bundle,platform:'IOS'}}})).data;
const cert=new X509Certificate(readFileSync(process.env.QATTA_SIGNING_CERTIFICATE));
const normalized=x=>x.replace(/[^a-f0-9]/gi,'').replace(/^0+/,'').toUpperCase();
const certs=await api('certificates?'+new URLSearchParams({'filter[certificateType]':'DISTRIBUTION,IOS_DISTRIBUTION',limit:'100'}));
const match=certs.data.find(x=>normalized(x.attributes.serialNumber)===normalized(cert.serialNumber));
if(!match)throw Error('Existing private key certificate is not an active Apple distribution certificate');
const profile=(await api('profiles',{data:{type:'profiles',attributes:{name:'Qatta App Store '+process.env.GITHUB_RUN_ID,profileType:'IOS_APP_STORE'},relationships:{bundleId:{data:{type:'bundleIds',id:id.id}},certificates:{data:[{type:'certificates',id:match.id}]}}}})).data;
writeFileSync(process.env.QATTA_PROFILE,Buffer.from(profile.attributes.profileContent,'base64'),{mode:0o600});
const apps=await api('apps?'+new URLSearchParams({'filter[bundleId]':bundle,limit:'10'}));
writeFileSync('QattaRelease/apple-registration.json',JSON.stringify({bundleId:bundle,bundleResource:id.id,profileId:profile.id,certificateId:match.id,app:apps.data.map(x=>({id:x.id,name:x.attributes.name})),certificateReused:true},null,2));
console.log('Qatta app identifier and App Store profile are ready using the existing certificate.');
