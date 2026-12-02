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
const apps=await get('apps?'+new URLSearchParams({'filter[bundleId]':bundle,limit:'10'}));
const ids=await get('bundleIds?'+new URLSearchParams({'filter[identifier]':bundle,limit:'10'}));
const certs=await get('certificates?'+new URLSearchParams({'filter[certificateType]':'DISTRIBUTION,IOS_DISTRIBUTION',limit:'100'}));
const status={checkedAt:new Date().toISOString(),bundleId:bundle,
 apps:apps.data.map(x=>({id:x.id,name:x.attributes.name,bundleId:x.attributes.bundleId,primaryLocale:x.attributes.primaryLocale})),
 bundleIds:ids.data.map(x=>({id:x.id,name:x.attributes.name,identifier:x.attributes.identifier})),
 distributionCertificates:certs.data.map(x=>({id:x.id,expirationDate:x.attributes.expirationDate,certificateType:x.attributes.certificateType})),
 signingArchivePresent:Boolean(process.env.APPLE_DISTRIBUTION_P12_BASE64),
 noAccountMutation:true};
writeFileSync('QattaRelease/status.json',JSON.stringify(status,null,2));
console.log(JSON.stringify(status));
