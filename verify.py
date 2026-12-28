import subprocess,json,plistlib,datetime
d=plistlib.loads(subprocess.check_output(['defaults','export','local.xdl.QuotaLens','-']))
a=json.loads(d.get('last',b'[]'))
print('accounts',len(a),'unique emails',len(set(x['name'] for x in a)))
for x in a: print(x['service'],len(x['limits']),x['issue'],datetime.datetime.fromtimestamp(x['stamp']+978307200).strftime('%H:%M:%S'))
