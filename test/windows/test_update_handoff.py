import argparse,hashlib,os,pathlib,shutil,subprocess,tempfile,time
P=pathlib.Path
ap=argparse.ArgumentParser();ap.add_argument('--helper',required=True);args=ap.parse_args();helper=P(args.helper).resolve()
def wait_file(p,timeout=12):
 end=time.monotonic()+timeout
 while time.monotonic()<end:
  if p.exists():return True
  time.sleep(.05)
 return False
with tempfile.TemporaryDirectory(prefix='vector-oss-updater-test-') as tmp:
 t=P(tmp);src=P(__file__).parent/'update_fixture';b=t/'build'
 cache=helper.parents[2]/'CMakeCache.txt'
 generator=next(line.split('=',1)[1] for line in cache.read_text(encoding='utf-8').splitlines() if line.startswith('CMAKE_GENERATOR:INTERNAL='))
 subprocess.run(['cmake','-S',str(src),'-B',str(b),'-G',generator,'-A','x64'],check=True)
 subprocess.run(['cmake','--build',str(b),'--config','Release'],check=True)
 fixture=b/'Release'/'UpdateFixture.exe'
 for scenario in ['success','rollback','corrupt','portable']:
  root=t/scenario;local=root/'local';profile=local/'Vector-OpenSource'/'updates';profile.mkdir(parents=True)
  legacy=local/'Vector';legacy.mkdir();sentinel=legacy/'preserve.txt';sentinel.write_text('legacy untouched')
  data=profile.parent/'workspace.json';data.write_text('{"notes":[{"id":"note-1"}],"tasks":[{"id":"task-2"}],"settings":{"theme":"dark"}}')
  initial=data.read_bytes();appdir=local/'Programs'/('Portable' if scenario=='portable' else 'Vector-OpenSource');appdir.mkdir(parents=True);app=appdir/'vector.exe';shutil.copy2(fixture,app);(appdir/'version.txt').write_text('old')
  downloads=root/'downloads';downloads.mkdir();installer=downloads/'Vector-Setup-x64-8.exe';shutil.copy2(fixture,installer)
  if scenario=='rollback':(downloads/'fail-mode').touch()
  sha=hashlib.sha256(installer.read_bytes()).hexdigest() if scenario!='corrupt' else '0'*64
  env=dict(os.environ,LOCALAPPDATA=str(local),APPDATA=str(local));ready=downloads/'ready';parent=subprocess.Popen([str(app),'parent'],env=env)
  try:
   proc=subprocess.Popen([str(helper),str(parent.pid),str(installer),str(ready),str(app),str(profile/'native-update.log'),sha],env=env)
   if scenario in ('success','rollback'):
    assert wait_file(ready),f'{scenario}: helper not ready'
    (profile/'quit.signal').touch();parent.wait(timeout=15);rc=proc.wait(timeout=30)
    assert rc==(0 if scenario=='success' else 7),(scenario,rc)
    assert wait_file(profile/'restarted.marker'),scenario
    assert (appdir/'version.txt').read_text()==('new' if scenario=='success' else 'old')
    assert (profile/'result.txt').read_text()==scenario
   else:
    assert proc.wait(timeout=15)==3 and not ready.exists() and parent.poll() is None
    assert (appdir/'version.txt').read_text()=='old' and (profile/'result.txt').read_text()=='rejected'
   assert data.read_bytes()==initial and sentinel.read_text()=='legacy untouched'
   print('PASS',scenario,flush=True)
  finally:
   if parent.poll() is None:parent.terminate();parent.wait(timeout=10)
