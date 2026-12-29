"""Check the built products, not just the Xcode settings. No signing keys needed."""
from pathlib import Path
import json, plistlib, sys, time, subprocess as sp
app = Path(sys.argv[1]).resolve()
evidence=Path('evidence'); evidence.mkdir(exist_ok=True)
def info(bundle):
    data=plistlib.loads((bundle/'Info.plist').read_bytes())
    assert (bundle/data['CFBundleExecutable']).is_file()
    return data
phone=info(app); (watch_path,)=list((app/'Watch').glob('*.app')); watch=info(watch_path)
pid=phone['CFBundleIdentifier'];wid=watch['CFBundleIdentifier']
assert wid==pid+'.watchkitapp' and watch['WKCompanionAppBundleIdentifier']==pid
for k in ['CFBundleShortVersionString','CFBundleVersion']:
    assert phone[k]==watch[k], (k,phone[k],watch[k])
(evidence/(app.parent.name+'.txt')).write_text(f"Embedded {wid} in {pid}, {phone['CFBundleShortVersionString']} ({phone['CFBundleVersion']})\n")
if '--launch' in sys.argv:
    def sim(*args): return sp.check_output(['xcrun','simctl',*args], text=True)
    devices=json.loads(sim('list','devices','available','--json'))['devices']
    udid=next(d['udid'] for k in reversed(list(devices)) if 'iOS-' in k for d in devices[k] if d['name'].startswith('iPhone'))
    sim('bootstatus',udid,'-b');sim('install',udid,str(app))
    launch=sim('launch',udid,pid);print(launch);time.sleep(15)
    running=sim('spawn',udid,'launchctl','list');assert any(pid in s and s.split()[0].isdigit() for s in running.splitlines()),'Runner exited'
    sim('io',udid,'screenshot',str(evidence/'iphone.png'))
