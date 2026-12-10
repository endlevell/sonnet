#!/usr/bin/env python3
"""Exercise the real catalog, RPC, QML renderer and native GIO launch with private fixture apps."""
import json
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
from acceptance import ROOT, stop, wait_for, measure


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--measure',action='store_true')
    args=parser.parse_args()
    output = Path('/tmp/sonnet-launcher-preview')
    output.mkdir(exist_ok=True)
    for name in ['launcher','search','selection','two-results','empty','error','light','progress']:
        (output/f'{name}.png').unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix='sonnet-launcher-') as temporary:
        base = Path(temporary)
        env = os.environ.copy()
        for key in ['XDG_RUNTIME_DIR','XDG_CONFIG_HOME','XDG_DATA_HOME','XDG_CACHE_HOME','XDG_STATE_HOME']:
            directory = base / key.lower()
            directory.mkdir(mode=0o700)
            env[key] = str(directory)
        system = base / 'system'
        apps = system / 'applications'
        apps.mkdir(parents=True)
        user_apps = Path(env['XDG_DATA_HOME']) / 'applications'
        user_apps.mkdir()
        env.update(XDG_DATA_DIRS=str(system), XDG_CURRENT_DESKTOP='Hyprland', QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software', SONNET_CAPTURE_DIR=str(output), PYWAL_CACHE_DIR=str(base/'wal'))
        marker = base / 'launch.json'
        probe = base / 'launch probe.py'
        probe.write_text('import json,sys\nfrom pathlib import Path\nPath('+repr(str(marker))+').write_text(json.dumps(sys.argv[1:]))\n')
        for i,name in enumerate(['Aurora Browser','Blender','Code Editor','Files','Terminal']):
            keywords='web;pair;' if i<2 else 'web;'
            (apps/f'app-{i}.desktop').write_text('[Desktop Entry]\nType=Application\nName='+name+'\nGenericName=Fixture application\nKeywords='+keywords+'\nIcon=application-x-executable\nExec=/usr/bin/python3 "'+str(probe)+'" "argument with spaces"\n')
        (apps/'hidden.desktop').write_text('[Desktop Entry]\nType=Application\nName=Hidden\nExec=true\n')
        (user_apps/'hidden.desktop').write_text('[Desktop Entry]\nHidden=true\n')
        (apps/'nodisplay.desktop').write_text('[Desktop Entry]\nType=Application\nName=Invisible\nNoDisplay=true\nExec=true\n')
        (apps/'kde.desktop').write_text('[Desktop Entry]\nType=Application\nName=KDE only\nOnlyShowIn=KDE;\nExec=true\n')
        shell = base / 'shell'
        for folder in ['core','ui']:
            shutil.copytree(ROOT/'shell'/folder, shell/folder)
        shutil.copytree(ROOT/'assets', base/'assets')
        (shell/'shell.qml').write_text((ROOT/'tests/launcher.qml').read_text().replace('"../shell/core"','"core"').replace('"../shell/ui"','"ui"'))
        binary = ROOT/'target/release/sonnet'
        def cli(*args, okay=True):
            result = subprocess.run([str(binary),'--json',*args], env=env, capture_output=True, text=True, timeout=5)
            if okay and result.returncode: raise AssertionError(result.stderr)
            return json.loads(result.stdout) if okay else result
        def rpc(fn,*args): return cli('ipc','launcher',fn,*[json.dumps(a) for a in args])
        def qs(fn,*args):
            result = subprocess.run(['qs','ipc','-p',str(shell),'call','probe',fn,*args],env=env,capture_output=True,text=True,timeout=5)
            if result.returncode: raise AssertionError(result.stderr)
            return result.stdout
        def geometry(): return json.loads(qs('state'))
        def rows(): return json.loads(qs('rows'))
        def highlight(): return json.loads(qs('highlight'))
        def settled():
            def check():
                state=geometry()
                return state if not state['moving'] and abs(state['height']-state['targetHeight'])<.5 and abs(state['width']-320)<1 else None
            return wait_for(check,'launcher content height settling')
        def capture(name):
            settled()
            qs('capture',name)
            wait_for(lambda: (output/f'{name}.png').exists(),name)
        processes = []
        with (base/'daemon.log').open('w') as daemon_log, (base/'qs.log').open('w') as qml_log:
            try:
                daemon = subprocess.Popen([str(binary),'daemon'],env=env,stdout=daemon_log,stderr=daemon_log)
                processes.append(daemon)
                wait_for(lambda: (Path(env['XDG_RUNTIME_DIR'])/'sonnet.sock').exists(), 'daemon socket')
                qml = subprocess.Popen(['qs','-p',str(shell),'--no-color'],env=env,stdout=qml_log,stderr=qml_log)
                processes.append(qml)
                wait_for(lambda: cli('status')['qml_clients']==1, 'QML connection')
                rpc('toggle')
                state = wait_for(lambda: (s if (s:=rpc('get'))['total']==5 else None), 'visible XDG catalog')
                assert len(state['items'])==3 and state['selected']==0, state
                time.sleep(1)
                assert int(qs('fallbackCount').strip())==3, 'missing native icons must use vector fallback'
                capture('launcher')
                full_height=geometry()['height']
                assert highlight()['y']==0 and highlight()['height']==36
                assert abs(rows()['items'][0]['iconScale']-1.04)<.001
                qs('reverseHighlight')
                reversal=wait_for(lambda: sample if (sample:=json.loads(qs('highlightReversal'))) and sample['settled'] else None,
                                  'highlight reverses and settles')
                assert reversal['at']<72 and reversal['peak']>reversal['at']+.25, reversal
                initial_rows=rows()
                assert initial_rows['count']==3 and len(initial_rows['items'])==3
                tracked=initial_rows['items'][1]['id']
                qs('remember','1')
                state=rpc('move',1)
                wait_for(lambda:0<highlight()['y']<36,'shared highlight springs toward next slot')
                assert qs('retained','1').strip()=='true' and not any(x['entering'] for x in rows()['items'])
                state=rpc('move',1)
                state=rpc('move',1)
                assert len(state['items'])==3 and state['selected']==2 and state['items'][2]['name']=='Files', state
                wait_for(lambda:any(x['id']==tracked and 0<x['y']<36 for x in rows()['items']),'retained row moves between slots')
                wait_for(lambda:any(x['entering'] for x in rows()['items']),'new row entrance')
                assert qs('retained','0').strip()=='true', 'scrolling should retain the row shared by both result slices'
                assert rows()['count']==3, 'no extra outgoing rows'
                wait_for(lambda:[x['y'] for x in rows()['items']]==[0,36,72],'three aligned result rows')
                wait_for(lambda:highlight()['y']==72,'shared highlight reaches latest selection')
                qs('typeQuery','code')
                state=wait_for(lambda: (s if (s:=rpc('get'))['query']=='code' else None),'typed query')
                assert state['total']==1 and state['items'][0]['name']=='Code Editor', state
                assert json.loads(qs('inputState'))=={'text':'code','focused':True,'selectedRows':1}
                wait_for(lambda:any(0<x['opacity']<1 and not x['enabled'] for x in rows()['leaving']),'removed row fades without input')
                wait_for(lambda: (g if (g:=geometry())['targetHeight']+1<g['height']<full_height-1 else None),'smooth shrink to one result')
                capture('search')
                one_height=geometry()['height']
                assert abs(full_height-one_height-72)<1, 'one result must release two 36px rows'
                qs('typeQuery','CDE WEB')
                state=wait_for(lambda: (s if (s:=rpc('get'))['query']=='CDE WEB' else None),'fuzzy name and keyword query')
                assert state['total']==1 and state['items'][0]['name']=='Code Editor', state
                qs('selectQuery')
                capture('selection')
                qs('typeQuery','web')
                wait_for(lambda: (g if one_height+1<(g:=geometry())['height']<full_height-1 else None),'smooth growth')
                qs('typeQuery','code')
                assert one_height<geometry()['height']<full_height, 'retarget must preserve in-flight height'
                settled()
                qs('typeQuery','pair')
                wait_for(lambda: rpc('get')['total']==2,'two matching results')
                capture('two-results')
                assert abs(geometry()['height']-one_height-36)<1, 'two results need exactly one additional row'
                qs('reduceMotion','true')
                qs('typeQuery','code')
                wait_for(lambda: rpc('get')['query']=='code','reduced-motion query')
                instant=geometry()
                assert abs(instant['height']-instant['targetHeight'])<.5, 'reduced motion must resize immediately'
                assert not any(x['entering'] for x in rows()['items']), 'reduced motion should skip row entrance'
                assert highlight()['y']==0 and highlight()['height']==36 and rows()['items'][0]['iconScale']==1
                qs('status',"Couldn't open app. Check its desktop entry.")
                capture('error')
                assert abs(geometry()['height']-one_height-20)<1, 'errors must receive their own status space'
                qs('status','')
                qs('reduceMotion','false')
                qs('typeQuery','web')
                wait_for(lambda: rpc('get')['query']=='web','full results before error')
                settled()
                qs('status',"Couldn't open app. Check its desktop entry.")
                settled()
                assert abs(geometry()['height']-full_height-20)<1, 'full results plus status must fit the native window'
                qs('status','')
                qs('typeQuery','unfindable')
                state=wait_for(lambda: (s if (s:=rpc('get'))['query']=='unfindable' else None),'empty query')
                assert state['items']==[] and state['selected'] is None
                capture('empty')
                assert abs(geometry()['height']-one_height)<1, 'empty state must remain one row high'
                assert cli('ipc','launcher','search',json.dumps('x'*257),okay=False).returncode==1
                assert cli('ipc','launcher','move','5',okay=False).returncode==1
                assert cli('ipc','launcher','launch',json.dumps('/tmp/evil.desktop'),okay=False).returncode==1
                qs('typeQuery','web')
                wait_for(lambda: rpc('get')['query']=='web','keyword query')
                qs('light')
                capture('light')
                assert cli('ipc','motion','set','{"launcherHighlightSpring":7.5,"launcherPressDuration":100}')=={'launcherHighlightSpring':7.5,'launcherPressDuration':100}
                wait_for(lambda:highlight()['spring']==7.5,'launcher highlight tuning reaches QML')
                qs('accept','true')
                wait_for(lambda:cli('ipc','island','get')=='collapsed','cancel pressed launch')
                time.sleep(.12)
                assert not marker.exists(), 'dismissal must cancel pending activation'
                rpc('toggle')
                wait_for(lambda:rpc('get')['query']=='','reopen for press test')
                settled()
                qs('accept','false')
                wait_for(lambda:rows()['items'][0]['scale']<1,'press scales row before activation')
                wait_for(lambda:(s:=geometry())['mode']=='launch-progress' and s['progressLoaded'] and s['phase']>.35,
                         'app activation morphs to a running progress bar')
                corners = json.loads(qs('progressCorners'))
                assert all(corners.values()), corners
                qs('captureProgress')
                wait_for(lambda:(output/'progress.png').is_file(),'progress capture')
                wait_for(marker.exists, 'native desktop-file activation')
                assert json.loads(marker.read_text())==['argument with spaces']
                wait_for(lambda: cli('ipc','island','get')=='collapsed', 'collapse after launch')
                time.sleep(1)
                assert not geometry()['loaded'] and not geometry()['progressLoaded'], 'both launcher panes must unload'
                rpc('toggle')
                wait_for(lambda: rpc('get')['query']=='', 'fresh query on reopen')
                time.sleep(1)
                assert json.loads(qs('inputState'))['text']=='', 'settled reopen must reset the displayed query'
                qs('typeQuery','code')
                wait_for(lambda: rpc('get')['query']=='code','query before rapid reopen')
                cli('island','collapsed')
                time.sleep(.08)
                rpc('toggle')
                wait_for(lambda: rpc('get')['query']=='','rapid reopen session')
                wait_for(lambda: (s['text']=='' and s['focused']) if (s:=json.loads(qs('inputState'))) else False,'rapid reopen input reset/focus')
                if args.measure:
                    time.sleep(1)
                    open_idle=measure({'daemon':daemon,'qs':qml})
                cli('island','collapsed')
                if args.measure:
                    time.sleep(1)
                    closed_idle=measure({'daemon':daemon,'qs':qml})
                    print(json.dumps({'launcher_open':open_idle,'collapsed':closed_idle},indent=2))
                logs=(base/'qs.log').read_text()
                assert not any(e in logs for e in ['ReferenceError','TypeError','Error:','Failed to load configuration','could not render icon','could not read icon','Cannot set a duration']), logs
                for name in ['launcher','search','two-results','empty','error','light']:
                    wait_for(lambda: (output/f'{name}.png').exists(),name)
                print('Launcher catalog/search, 0/1/2/3-result height, smooth retargeting, reduced motion, error spacing, navigation, GIO launch and reopen/unload: passed')
                print(logs)
            finally:
                for process in reversed(processes): stop(process)
    print(f'Captures: {output}')


if __name__=='__main__': main()
