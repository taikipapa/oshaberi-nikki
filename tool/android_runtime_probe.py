#!/usr/bin/env python3
"""Run real Android legacy reader against an exclusively owned disposable AVD."""
import argparse, datetime, hashlib, json, os, selectors, shlex, shutil, sqlite3, subprocess, sys, time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
ROOT = REPO / '.qa/android-runtime'
ADB = '/Users/nishiyama/Library/Android/sdk/platform-tools/adb'
PKG = 'com.daitaina.oshaberinikki'
SERIAL = 'emulator-5580'
PORT = '5039'

def raw_values():
    def entry(date, score, text):
        return dict(id='android-owned-'+date, targetDate=date, score=score, content=text,
                    characterId='serina', characterComment='元の反応😊', createdAt='2026-12-15T12:00:00.000Z',
                    updatedAt='2026-12-16T12:00:00.000Z', futureField={'keep': '未知値'})
    values={'diary_all_ids': json.dumps(['2026-12-16']),
            'diary_2026-12-16':json.dumps(entry('2026-12-16',80,'Androidの旧日記😊'),ensure_ascii=False),
            'diary_2026-12-15':json.dumps(entry('2026-12-15',40,'長い日本語と絵文字😊。'*300),ensure_ascii=False),
            'app_settings':json.dumps(dict(selectedCharacterId='serina',unlockedCharacterIds=['serina','unknown-future'],scoreInputMethod='manual',contentInputMethod='manual',futureSetting='保持'),ensure_ascii=False),
            'interstitial_last_date':datetime.date.today().isoformat(), 'unknown':'原文の未知キー'}
    return values

def generate(tag, mode):
    folder=ROOT/'fixtures'/tag
    assert not folder.exists(), 'Fresh owned fixture required'
    folder.mkdir(parents=True)
    values=raw_values();name='AsyncStorage' if mode=='room' else 'RKStorage'
    table='Storage' if mode=='room' else 'catalystLocalStorage'
    db=folder/name
    conn=sqlite3.connect(db);conn.execute(f'CREATE TABLE {table} (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)');conn.commit()
    if mode=='wal':
        conn.execute('PRAGMA journal_mode=WAL');conn.execute('PRAGMA wal_autocheckpoint=0')
    conn.executemany(f'INSERT INTO {table} VALUES (?,?)',values.items());conn.commit()
    if mode=='wal':
        snapshot=folder/'snapshot';snapshot.mkdir()
        for p in list(folder.iterdir()):
            if p.is_file():shutil.copyfile(p,snapshot/p.name)
        conn.close()
        for p in list(folder.iterdir()):
            if p.is_file():p.unlink()
        for p in snapshot.iterdir():shutil.move(str(p),folder/p.name)
        snapshot.rmdir()
        assert (folder/(name+'-wal')).stat().st_size>32
        # The main DB alone has no migrated rows: committed rows really reside in WAL.
        check=folder/'main-only';shutil.copyfile(db,check)
        c=sqlite3.connect(check)
        try: assert c.execute(f'SELECT count(*) FROM {table}').fetchone()[0]==0
        finally: c.close()
        check.unlink()
        for leftover in folder.glob("main-only-*"): leftover.unlink()
    else:conn.close()
    hot_pid=None
    if mode in ('hot','orphan-journal'):
        code="""import sqlite3,sys,signal
c=sqlite3.connect(sys.argv[1]);c.execute('PRAGMA cache_size=1');c.execute('PRAGMA synchronous=FULL');c.execute('PRAGMA cache_spill=1');c.execute('BEGIN IMMEDIATE');c.execute('UPDATE catalystLocalStorage SET value=value || ?',('x'*1048576,));print('ready',flush=True);signal.pause()
"""
        child=subprocess.Popen([sys.executable,'-c',code,str(db)],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
        try:
            selector=selectors.DefaultSelector();selector.register(child.stdout,selectors.EVENT_READ)
            assert selector.select(15) and child.stdout.readline().strip()=='ready'
            hot_pid=child.pid;child.terminate();child.communicate(timeout=8);assert child.returncode==-15
        finally:
            if child.poll() is None:child.terminate();child.communicate(timeout=8)
        journal=folder/(name+'-journal')
        assert journal.read_bytes()[:8]==bytes.fromhex('d9d505f920a163d7'), 'Expected a real hot journal header'
        if mode=='orphan-journal':db.unlink()
    files={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in folder.iterdir() if p.is_file()}
    meta={'tag':tag,'mode':mode,'raw':values,'files':files,'hot_writer_pid':hot_pid}
    (ROOT/(tag+'-fixture.json')).write_text(json.dumps(meta,ensure_ascii=False,indent=2))
    print(json.dumps({'generated':tag,'mode':mode,'files':files,'hot_writer_pid':hot_pid}),flush=True)
    return meta

def adb(*args, data=None, timeout=45):
    p=subprocess.run([ADB,'-P',PORT,'-s',SERIAL,*args],**({'input':data} if data is not None else {'stdin':subprocess.DEVNULL}),stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=timeout)
    if p.returncode:raise RuntimeError('adb failed: '+p.stderr.decode(errors='replace')[:1500])
    return p.stdout

def shell(*args, data=None):return adb('shell','-T',shlex.join(args),data=data)
def appsh(script, data=None):return shell('run-as',PKG,'sh','-c',script,data=data)
def identity():
    owner=json.loads((ROOT/'owner.json').read_text())
    avd=Path(owner['avd_path']);registry=Path(owner['registry'])/(owner['avd_name']+'.ini')
    assert owner['repo']==str(REPO) and avd==ROOT/'avd' and avd.resolve()==avd
    assert avd.is_dir() and registry.is_file(), 'Owned AVD absent: stop before adb or data mutation'
    assert ('path='+str(avd)) in registry.read_text()
    name=adb('emu','avd','name').decode().splitlines()[0].strip()
    assert name==owner['avd_name'] and owner['owner_session']=='01a280cf-b0b2-7033-88bf-8d602bf8608d'
    return owner

def source_hashes(names):return {name:hashlib.sha256(adb('exec-out','run-as',PKG,'cat','databases/'+name)).hexdigest() for name in names}
def states():
    names=appsh('find files/OshaberiFlutterV1 -maxdepth 1 -name "state-*.json" 2>/dev/null || true').decode().splitlines()
    if not names:return None
    name=sorted(names)[-1];env=json.loads(adb('exec-out','run-as',PKG,'cat',name));payload=env['payload']
    assert hashlib.sha256(payload.encode()).hexdigest()==env['sha256'];return json.loads(payload)
def ui():
    shell('uiautomator','dump','/sdcard/oshaberi-owned-window.xml')
    return adb('exec-out','cat','/sdcard/oshaberi-owned-window.xml').decode()
def launch():return shell('am','start','-W','-n',PKG+'/com.daitaina.oshaberinikki.MainActivity').decode()
def wait_ready(blocked):
    deadline=time.monotonic()+50
    while time.monotonic()<deadline:
        state=states()
        if state is not None:
            assert not blocked,'Blocked legacy read incorrectly published a state';return state
        if blocked:
            xml=ui()
            if '日記データを確認できませんでした' in xml:return None
        time.sleep(.5)
    raise RuntimeError('App did not reach expected ready/blocked state')
def verify(state, meta, edited=False):
    raw = meta['raw']
    assert state['schema'] == 3 and len(state['entries']) == 2
    assert state['legacyRaw'].keys() == raw.keys()
    for key, value in raw.items():
        if key not in {'diary_' + date for date in state['entries']}:
            assert state['legacyRaw'][key] == value
    for date,entry in state['entries'].items():
        expected=json.loads(meta['raw']['diary_'+date])
        for key in ('characterId', 'characterComment', 'reactionScore'):
            expected.pop(key, None)
            assert key not in entry
        assert json.loads(state['legacyRaw']['diary_' + date]) == expected
        assert entry['id']==expected['id'] and entry['createdAt']==expected['createdAt'] and entry['futureField']==expected['futureField']
        if not edited or date!='2026-12-16':assert entry==expected
    assert state['settings']['selectedCharacterId']=='serina' and 'unknown-future' in state['settings']['unlockedCharacterIds']
    assert state['settings']['futureSetting']=='保持' and state['lastInterstitialDate']==meta['raw']['interstitial_last_date']

def run_case(tag):
    identity();meta=json.loads((ROOT/(tag+'-fixture.json')).read_text());folder=ROOT/'fixtures'/tag
    shell('am','force-stop',PKG);assert shell('pm','clear',PKG).strip()==b'Success'
    shell('run-as',PKG,'mkdir','-p','databases')
    for name in meta['files']:appsh('cat > '+shlex.quote('databases/'+name),data=(folder/name).read_bytes())
    assert source_hashes(meta['files'])==meta['files']
    blocked=meta['mode'] in ('hot','orphan-journal','denied')
    if meta['mode']=='denied':shell('run-as',PKG,'chmod','000','databases')
    try:
        launch();state=wait_ready(blocked)
        xml=ui();(ROOT/(tag+'-ui.xml')).write_text(xml)
        assert (state is None)==blocked
        if state is not None:verify(state,meta)
    finally:
        if meta['mode']=='denied':shell('run-as',PKG,'chmod','700','databases')
    assert source_hashes(meta['files'])==meta['files']
    if not blocked:
        shell('am','force-stop',PKG);launch();reopened=wait_ready(False);verify(reopened,meta)
        assert reopened==state and source_hashes(meta['files'])==meta['files']
    report={'case':tag,'mode':meta['mode'],'blocked':blocked,'statePublished':state is not None,
            'sourceFilesUnchanged':True,'revision':None if state is None else state['revision'],
            'entryCount':None if state is None else len(state['entries']),'verified':True}
    (ROOT/(tag+'-result.json')).write_text(json.dumps(report,indent=2));print(json.dumps(report),flush=True)

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('action',choices=['generate','case','verify-ui']);parser.add_argument('tag');parser.add_argument('--mode');args=parser.parse_args()
    if args.action=='generate':generate(args.tag,args.mode or args.tag)
    elif args.action=='case':run_case(args.tag)
    else:
        identity();meta=json.loads((ROOT/(args.tag+'-fixture.json')).read_text());state=states();verify(state,meta,edited=True)
        assert state['entries']['2026-12-16']['content']!=json.loads(meta['raw']['diary_2026-12-16'])['content']
        assert state['entries']['2026-12-16']['score']==82
        assert '2026-12-17' in state['drafts'] and '2026-12-16' not in state['drafts']
        assert source_hashes(meta['files'])==meta['files']
        shell('run-as',PKG,'chmod','000','databases')
        try:
            shell('am','force-stop',PKG);launch();assert wait_ready(False)==state
            xml=ui();assert 'おしゃべり日記' in xml and '日記データを確認できませんでした' not in xml
        finally:shell('run-as',PKG,'chmod','700','databases')
        assert source_hashes(meta['files'])==meta['files']
        report={'verified':True,'revision':state['revision'],'entryCount':len(state['entries']),'newBody':state['entries']['2026-12-16']['content'],'drafts':list(state['drafts']),'legacyRawSanitized':True,'sourceFilesUnchanged':True,'originalIdentityAndUnknownValuesPreserved':True,'restartWithUnreadableLegacySucceeded':True}
        (ROOT/'android-ui-result.json').write_text(json.dumps(report,ensure_ascii=False,indent=2));print(json.dumps(report,ensure_ascii=False))
