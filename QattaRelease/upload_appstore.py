"""Validate and upload an already signed Qatta IPA on a macOS CI runner.

Only run after the owner confirms the available store name and its app record
exists. Credentials stay in Actions secrets. Never creates apps or review submissions.
"""
import base64,hashlib,json,os,plistlib,re,subprocess,tempfile,zipfile
from pathlib import Path
BUNDLE='com.daftargroup.daftarQatta'
def apple(args,env,label):
 p=subprocess.run([*args,'--output-format','xml'],env=env,capture_output=True)
 try:r=plistlib.loads(p.stdout)
 except (plistlib.InvalidFileException,ValueError):raise RuntimeError(label+': invalid Apple receipt') from None
 if p.returncode or r.get('product-errors') or re.search(rb'\bERROR:',p.stderr,re.I) or not r.get('success-message'):
  print(label+': '+json.dumps(r.get('product-errors',[]),ensure_ascii=True)[:2500])
  raise RuntimeError(label+': Apple did not confirm acceptance')
 print(label+': Apple confirmed acceptance')
def main():
 ipa=Path(os.environ['QATTA_SIGNED_IPA']).resolve()
 report=json.loads(Path(os.environ['QATTA_DISTRIBUTION_REPORT']).read_text())
 assert report['code_signed'] is True and report['bundle_id']==BUNDLE
 assert report['version']=='2.0.0' and report['build']=='5'
 assert report['source_commit']==os.environ['QATTA_EXPECTED_SOURCE']
 assert hashlib.sha256(ipa.read_bytes()).hexdigest()==report['sha256']
 # An actual app record with the owner's confirmed name must be checked using
 # App Store Connect before this script. A rejected requested name is not approval.
 target=json.loads(Path(os.environ['QATTA_CONFIRMED_APP_RECORD']).read_text())
 assert target['bundleId']==BUNDLE and target['id']
 assert target['name']==os.environ['QATTA_CONFIRMED_STORE_NAME']
 assert target['ownerNameConfirmation'] is True
 with tempfile.TemporaryDirectory(prefix='qatta-upload-',dir=os.environ['RUNNER_TEMP']) as folder:
  root=Path(folder)
  with zipfile.ZipFile(ipa) as z:
   assert z.testzip() is None
   for n in z.namelist():assert not Path(n).is_absolute() and '..' not in Path(n).parts
   z.extractall(root/'app')
  apps=list((root/'app/Payload').glob('*.app'));assert len(apps)==1
  app=apps[0];meta=plistlib.loads((app/'Info.plist').read_bytes())
  assert meta['CFBundleIdentifier']==BUNDLE and meta['UIDeviceFamily']==[1]
  assert meta['CFBundleDisplayName']==target['name']
  assert meta['CFBundleShortVersionString']=='2.0.0' and meta['CFBundleVersion']=='5'
  subprocess.run(['codesign','--verify','--deep','--strict',str(app)],check=True,capture_output=True)
  api=root/'keys';api.mkdir(mode=0o700)
  keyid=os.environ['ASC_KEY_ID'];assert re.fullmatch('[A-Z0-9]+',keyid)
  key=api/('AuthKey_'+keyid+'.p8');key.write_bytes(base64.b64decode(os.environ['ASC_PRIVATE_KEY_BASE64'],validate=True));key.chmod(0o600)
  env={**os.environ,'API_PRIVATE_KEYS_DIR':str(api)}
  auth=['--apiKey',keyid,'--apiIssuer',os.environ['ASC_ISSUER_ID']]
  apple(['xcrun','altool','--validate-app','-f',str(ipa),'-t','ios',*auth],env,'Validate Qatta')
  apple(['xcrun','altool','--upload-app','-f',str(ipa),'-t','ios',*auth],env,'Upload Qatta')
  report.update(upload_accepted=True,app_id=target['id'],store_name=target['name'],apple_processing_confirmed=False,app_store_review_submitted=False)
  Path('qatta-upload-receipt.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
