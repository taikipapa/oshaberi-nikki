#!/usr/bin/env python3
"""Owned fixture only: TERM a writer before atomic rename, reopen, retry once."""
import json,selectors,subprocess,sys,time
from pathlib import Path
repo=Path(__file__).resolve().parent.parent
folder=Path(sys.argv[1]).resolve()
assert folder.is_relative_to(repo/'.qa') and not folder.exists(), 'Fresh owned fixture path required'
dart='/Users/nishiyama/Development/flutter/bin/cache/dart-sdk/bin/dart'
base=[dart,'--packages=.dart_tool/package_config.json','tool/restart_probe.dart']
def run(mode):
 process=subprocess.Popen(base+[mode,str(folder)],cwd=repo/'flutter_app',stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
 try: stdout,stderr=process.communicate(timeout=30)
 except subprocess.TimeoutExpired:
  process.terminate()
  try: process.communicate(timeout=8)
  except subprocess.TimeoutExpired: raise RuntimeError('Owned probe resisted TERM; retained for diagnosis')
  raise RuntimeError('Owned probe exceeded bounded runtime')
 if process.returncode!=0: raise RuntimeError('Probe failed: '+stderr[:2000])
 rows=[json.loads(line) for line in stdout.splitlines() if line.startswith('{')]
 assert rows and rows[-1].get('verified') is True
 return rows[-1]
seed=run('seed')
child=subprocess.Popen(base+['interrupt',str(folder)],cwd=repo/'flutter_app',stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
try:
 selector=selectors.DefaultSelector();selector.register(child.stdout,selectors.EVENT_READ)
 deadline=time.monotonic()+25;checkpoint=None
 while time.monotonic()<deadline:
  if selector.select(timeout=min(1,max(0,deadline-time.monotonic()))):
   line=child.stdout.readline()
   if not line: break
   try: row=json.loads(line)
   except ValueError: continue
   if row.get('checkpoint')=='before-rename': checkpoint=row;break
 assert checkpoint and checkpoint['pid']==child.pid, 'Owned writer checkpoint missing'
 child.terminate() # TERM only; never kill -9 or stop another task.
 child.wait(timeout=8)
 assert child.returncode!=0, 'Writer ended without interruption'
finally:
 if child.poll() is None:
  child.terminate()
  try: child.wait(timeout=8)
  except subprocess.TimeoutExpired: raise RuntimeError('Owned child resisted TERM; retained for diagnosis')
reopened=run('reopen');retried=run('retry');final=run('reopenRetry')
assert reopened['revision']==seed['revision'] and retried['revision']==seed['revision']+1 and final['revision']==retried['revision']
report={'seed':seed,'interruptedPid':checkpoint['pid'],'terminatedBy':'TERM','reopened':reopened,'retried':retried,'final':final,'singleEntryPreserved':True}
output=folder.parent/(folder.name+'-report.json');output.write_text(json.dumps(report,indent=2));print(json.dumps(report))
