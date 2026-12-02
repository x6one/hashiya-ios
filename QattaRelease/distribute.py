"""Archive and export Qatta with the existing team identity in an ephemeral keychain."""
import base64,datetime,hashlib,json,os,plistlib,re,secrets,shutil,subprocess,tempfile,zipfile
from pathlib import Path
BUNDLE='com.daftargroup.daftarQatta'
TEAM='ZUB6SJFQA3'
def run(args,label,env=None,capture=False):
 p=subprocess.run(args,capture_output=capture,env=env)
 if p.returncode:raise RuntimeError(label+' failed ('+str(p.returncode)+')')
 return p.stdout if capture else None
def private(path,data):path.write_bytes(data);path.chmod(0o600)
def main():
 root=Path.cwd();out=root/'QattaRelease/output';out.mkdir(parents=True,exist_ok=True)
 original=re.findall(r'"([^"]+)"',run(['security','list-keychains','-d','user'],'Read keychains',capture=True).decode())
 installed=None
 with tempfile.TemporaryDirectory(prefix='qatta-signing-',dir=os.environ['RUNNER_TEMP']) as tmp:
  p=Path(tmp);chain=p/'distribution.keychain-db';password=secrets.token_urlsafe(32)
  try:
   archive=p/'distribution.p12';private(archive,base64.b64decode(os.environ['APPLE_DISTRIBUTION_P12_BASE64'],validate=True))
   openssl=Path(run(['brew','--prefix','openssl@3'],'Locate OpenSSL',capture=True).decode().strip())/'bin/openssl'
   key=p/'key.pem';traditional=p/'rsa.pem';cert=p/'cert.pem'
   for f in [key,traditional,cert]:private(f,b'')
   env={**os.environ,'QATTA_P12_PASSWORD':os.environ['APPLE_DISTRIBUTION_P12_PASSWORD']}
   run([str(openssl),'pkcs12','-in',str(archive),'-passin','env:QATTA_P12_PASSWORD','-nocerts','-noenc','-out',str(key)],'Decode signing key',env,True)
   run([str(openssl),'pkey','-in',str(key),'-traditional','-out',str(traditional)],'Prepare RSA key',capture=True)
   run([str(openssl),'pkcs12','-in',str(archive),'-passin','env:QATTA_P12_PASSWORD','-clcerts','-nokeys','-out',str(cert)],'Decode certificate',env,True)
   profile=p/'qatta.mobileprovision'
   approved=root/'QattaRelease/Qatta-AppStore.mobileprovision'
   assert hashlib.sha256(approved.read_bytes()).hexdigest()=='b2e12238fd8a289515cc07423064b8fefe04b5d35111625f1732ec76690fcc84'
   private(profile,approved.read_bytes())
   info=plistlib.loads(run(['security','cms','-D','-i',str(profile)],'Decode app profile',capture=True));ent=info['Entitlements'];prefix=info['ApplicationIdentifierPrefix'][0]
   assert info['TeamIdentifier']==[TEAM] and ent['application-identifier']==prefix+'.'+BUNDLE and ent['get-task-allow'] is False
   assert not info.get('ProvisionedDevices') and not info.get('ProvisionsAllDevices')
   assert info['ExpirationDate']>datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
   assert len(info['DeveloperCertificates'])==1
   identity=hashlib.sha1(info['DeveloperCertificates'][0]).hexdigest().upper();uuid=info['UUID']
   assert re.fullmatch('[A-Fa-f0-9-]{36}',uuid)
   profiles=Path.home()/'Library/MobileDevice/Provisioning Profiles';profiles.mkdir(parents=True,exist_ok=True)
   installed=profiles/(uuid+'.mobileprovision');assert not installed.exists();private(installed,profile.read_bytes())
   for args,label in [(['security','create-keychain','-p',password,str(chain)],'Create keychain'),(['security','set-keychain-settings','-lut','21600',str(chain)],'Configure keychain'),(['security','unlock-keychain','-p',password,str(chain)],'Unlock keychain')]:run(args,label,capture=True)
   for f in [traditional,cert]:run(['security','import',str(f),'-k',str(chain),'-T','/usr/bin/codesign','-T','/usr/bin/security'],'Import identity',capture=True)
   for f in [key,traditional,cert,archive]:f.unlink()
   run(['security','set-key-partition-list','-S','apple-tool:,apple:,codesign:','-s','-k',password,str(chain)],'Allow codesign',capture=True)
   run(['security','list-keychains','-d','user','-s',str(chain),*original],'Use ephemeral keychain',capture=True)
   assert identity in run(['security','find-identity','-v','-p','codesigning',str(chain)],'Verify identity',capture=True).decode()
   app=root/'daftar_qatta';os.chdir(app)
   run(['flutter','build','ios','--release','--config-only','--no-codesign','--no-pub'],'Generate release settings')
   xcarchive=out/'Qatta.xcarchive'
   run(['xcodebuild','-workspace','ios/Runner.xcworkspace','-scheme','Runner','-configuration','Release','-sdk','iphoneos','-destination','generic/platform=iOS','-archivePath',str(xcarchive),'archive','DEVELOPMENT_TEAM='+TEAM,'CODE_SIGN_STYLE=Manual','CODE_SIGN_IDENTITY='+identity,'PROVISIONING_PROFILE_SPECIFIER='+uuid],'Archive Qatta')
   options=p/'ExportOptions.plist';private(options,plistlib.dumps({'method':'app-store-connect','destination':'export','teamID':TEAM,'signingStyle':'manual','signingCertificate':identity,'provisioningProfiles':{BUNDLE:uuid},'uploadSymbols':True,'stripSwiftSymbols':True}))
   run(['xcodebuild','-exportArchive','-archivePath',str(xcarchive),'-exportPath',str(out/'Export'),'-exportOptionsPlist',str(options)],'Export App Store IPA')
   ipas=list((out/'Export').glob('*.ipa'));assert len(ipas)==1
   verify=p/'verify'
   with zipfile.ZipFile(ipas[0]) as z:
    assert z.testzip() is None
    for n in z.namelist():assert not Path(n).is_absolute() and '..' not in Path(n).parts
    z.extractall(verify)
   apps=list((verify/'Payload').glob('*.app'));assert len(apps)==1
   built=apps[0];meta=plistlib.loads((built/'Info.plist').read_bytes())
   assert meta['CFBundleIdentifier']==BUNDLE and meta['UIDeviceFamily']==[1]
   assert meta['CFBundleDisplayName']=='دفتر القطه' and meta['CFBundleShortVersionString']=='2.0.0' and meta['CFBundleVersion']=='5'
   assert int(re.search(r'\d+',meta['DTSDKName']).group())>=26
   run(['codesign','--verify','--deep','--strict',str(built)],'Verify IPA signature')
   signed=plistlib.loads(run(['codesign','-d','--entitlements',':-',str(built)],'Verify entitlements',capture=True))
   assert signed['application-identifier']==prefix+'.'+BUNDLE and signed['get-task-allow'] is False
   run(['xcrun','lipo',str(built/meta['CFBundleExecutable']),'-verify_arch','arm64'],'Verify device architecture')
   sha=hashlib.sha256(ipas[0].read_bytes()).hexdigest()
   report={'source_commit':os.environ['GITHUB_SHA'],'canonical_app_source':'291e066e9fbad0a700e58ec0ae9db2a4cb20d236','bundle_id':BUNDLE,'version':'2.0.0','build':'5','team':TEAM,'sdk':meta['DTSDKName'],'code_signed':True,'sha256':sha,'upload_accepted':False,'app_store_review_submitted':False,'installation':'App Store distribution. Requires TestFlight or App Store processing; not for direct GBox installation.'}
   (out/'distribution-report.json').write_text(json.dumps(report,indent=2))
   destination=out/'Qatta-2.0.0-AppStore.ipa';shutil.copy2(ipas[0],destination)
   (out/'SHA256SUMS').write_text(sha+'  '+destination.name+'\n')
  finally:
   os.chdir(root)
   subprocess.run(['security','list-keychains','-d','user','-s',*original],capture_output=True)
   if chain.exists():subprocess.run(['security','delete-keychain',str(chain)],capture_output=True)
   if installed and installed.exists():installed.unlink()
if __name__=='__main__':main()
