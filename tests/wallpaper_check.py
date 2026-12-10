#!/usr/bin/env python3
"""Run the real picker/daemon against private images and a controlled wallpaper helper."""
import argparse
import binascii
import json
import os
from pathlib import Path
import shlex
import shutil
import struct
import subprocess
import tempfile
import time
import zlib
from acceptance import ROOT, measure, stop, wait_for


def image_fixture(path, color):
    def chunk(kind, data):
        return struct.pack('!I',len(data))+kind+data+struct.pack('!I',binascii.crc32(kind+data)&0xffffffff)
    width,height=256,144
    raw=b''.join(b'\0'+bytes(max(0,min(255,c+int(24*x/width)-int(16*y/height))) for x in range(width) for c in color) for y in range(height))
    path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('!2I5B',width,height,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(raw))+chunk(b'IEND',b''))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--measure',action='store_true')
    parser.add_argument('--native',action='store_true',help='capture through the real Wayland/RHI renderer; requires WAYLAND_DISPLAY')
    args=parser.parse_args()
    output=Path('/tmp/sonnet-wallpaper-preview'); output.mkdir(exist_ok=True)
    if args.native:
        for name in ['empty','picker','moving','wrapped','light','single','drop','impact','check','return']:
            (output/f'{name}.png').unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix='sonnet-wallpaper-') as temporary:
        base=Path(temporary); env=os.environ.copy(); desktop_env=env.copy(); original_home=Path.home()
        display=env.get('WAYLAND_DISPLAY')
        if args.native:
            if not display: parser.error('--native requires WAYLAND_DISPLAY')
            if not Path(display).is_absolute():
                runtime=env.get('XDG_RUNTIME_DIR')
                if not runtime: parser.error('relative WAYLAND_DISPLAY requires XDG_RUNTIME_DIR')
                display=str(Path(runtime)/display)
        for key in ['HOME','XDG_RUNTIME_DIR','XDG_CONFIG_HOME','XDG_CACHE_HOME','XDG_STATE_HOME','XDG_DATA_HOME']:
            directory=base/key.lower(); directory.mkdir(mode=0o700); env[key]=str(directory)
        if args.native:
            env.update(WAYLAND_DISPLAY=display,QT_QPA_PLATFORM='wayland',QT_QUICK_BACKEND='rhi')
            # The test window can land on a different refresh rate from Qt's
            # primary screen. Test wall-clock pacing with the elapsed-time driver.
            env['QSG_USE_SIMPLE_ANIMATION_DRIVER']='1'
        else: env.update(QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software')
        env.update(HYPR_CONFIG_ROOT=str(base/'hypr'),PYWAL_CACHE_DIR=str(base/'wal'),SONNET_CAPTURE_DIR=str(output))
        fonts=base/'fonts.conf'
        fonts.write_text('<fontconfig><include>/etc/fonts/fonts.conf</include><dir>'+str(original_home/'.local/share/fonts')+'</dir></fontconfig>')
        env['FONTCONFIG_FILE']=str(fonts)
        folder=Path(env['HOME'])/'Pictures/Wallpaper'
        marker=base/'applied.json'; mode=base/'mode'; mode.write_text('success')
        palette=Path(env['XDG_CACHE_HOME'])/'hypr/pywal/colors/colors.json'
        saved=Path(env['XDG_STATE_HOME'])/'hypr/wallpaper'
        program=base/'apply.py'
        program.write_text('''import json,os,sys,time,subprocess
from pathlib import Path
base=Path(__file__).parent
mode=(base/'mode').read_text()
if mode=='fail':
    time.sleep(.8)
    raise SystemExit(7)
if mode=='slow': time.sleep(.8)
if mode=='hold':
    child=subprocess.Popen([sys.executable,'-c','import time; time.sleep(30)'])
    (base/'child.pid').write_text(str(child.pid))
    time.sleep(30)
image=Path(sys.argv[1]).resolve()
palette=Path(os.environ['XDG_CACHE_HOME'])/'hypr/pywal/colors/colors.json'
palette.parent.mkdir(parents=True,exist_ok=True)
raw={'wallpaper':str(image),'special':{'background':'#203044','foreground':'#f4f2ee'},'colors':{'color4':'#65ccaa'}}
if mode=='invalid': raw['colors']['color4']='not-a-color'
palette.write_text(json.dumps(raw))
saved=Path(os.environ['XDG_STATE_HOME'])/'hypr/wallpaper'
saved.parent.mkdir(parents=True,exist_ok=True)
saved.write_text(str(image)+'\\n')
(base/'applied.json').write_text(json.dumps(sys.argv[1:]))
''')
        helper=Path(env['HYPR_CONFIG_ROOT'])/'scripts/wallpaper/restore'; helper.parent.mkdir(parents=True)
        helper.write_text('#!/bin/sh\nexec /usr/bin/python3 '+shlex.quote(str(program))+' "$@"\n')
        shell=base/'shell'
        for name in ['core','ui']: shutil.copytree(ROOT/'shell'/name,shell/name)
        shutil.copytree(ROOT/'assets',base/'assets')
        (shell/'shell.qml').write_text((ROOT/'tests/wallpaper.qml').read_text().replace('"../shell/core"','"core"').replace('"../shell/ui"','"ui"'))
        binary=ROOT/'target/release/sonnet'
        def cli(*items,okay=True):
            r=subprocess.run([str(binary),'--json',*items],env=env,capture_output=True,text=True,timeout=5)
            if okay and r.returncode: raise AssertionError(r.stderr)
            return json.loads(r.stdout) if okay else r
        def rpc(fn,*items):return cli('ipc','wallpaper',fn,*[json.dumps(v) for v in items])
        def qs(fn,*items):
            r=subprocess.run(['qs','ipc','-p',str(shell),'call','probe',fn,*items],env=env,capture_output=True,text=True,timeout=5)
            if r.returncode: raise AssertionError(r.stdout+r.stderr)
            return r.stdout
        def view():return json.loads(qs('state'))
        def gesture():return json.loads(qs('gestureState'))
        def gesture_capture(name):
            if args.native:
                qs('captureGesture',name)
                wait_for(lambda:(output/f'{name}.png').exists(),name)
        def gesture_finished():
            state=gesture()
            return not state['active'] and state['islandOpacity']==1
        def key(name):
            r=subprocess.run(['hyprctl','eval','hl.dispatch(hl.dsp.send_shortcut({mods="",key='+json.dumps(name)+'}))'],env=desktop_env,capture_output=True,text=True,timeout=5)
            assert r.returncode==0,r.stdout+r.stderr
        def settled():
            def check():
                s=view()
                return s if not s['moving'] and s['travel'] is not None and abs(s['height']-s['target'])<.5 and abs(s['travel']-s['position'])<.002 and s['images']==s['readyImages'] else None
            return wait_for(check,'picker image/motion settling')
        def capture(name):
            if args.native:
                qs('capture',name); wait_for(lambda:(output/f'{name}.png').exists(),name)
        def open_picker():
            previous=rpc('get')['session']
            cli('island','collapsed'); rpc('toggle'); wait_for(lambda:cli('ipc','island','get')=='wallpaper','picker mode')
            wait_for(lambda:rpc('get')['session']!=previous,'fresh picker session')
        processes=[]
        with (base/'daemon.log').open('w') as daemon_log,(base/'qs.log').open('w') as qml_log:
            try:
                daemon=subprocess.Popen([str(binary),'daemon'],env=env,stdout=daemon_log,stderr=daemon_log); processes.append(daemon)
                wait_for(lambda:(Path(env['XDG_RUNTIME_DIR'])/'sonnet.sock').exists(),'daemon socket')
                assert cli('ipc','motion','get')=={}
                cli('ipc','motion','set','{"widthSpring":3.7}')
                qml=subprocess.Popen(['qs','-p',str(shell),'--no-color'],env=env,stdout=qml_log,stderr=qml_log);processes.append(qml)
                wait_for(lambda:cli('status')['qml_clients']==1,'QML handshake')
                wait_for(lambda:view()['motion']==3.7,'spring override in subscribe snapshot')
                assert cli('ipc','motion','set','{"widthSpring":3.8}')=={'widthSpring':3.8}
                wait_for(lambda:view()['motion']==3.8,'live spring setting')
                assert cli('ipc','motion','reset')=={}
                motion_schema = cli('ipc','settings','schema')
                spring_default = next(spec['default'] for spec in motion_schema['controls']
                                      if spec['key'] == 'motion.widthSpring')
                wait_for(lambda:view()['motion']==spring_default,'spring reset')
                open_picker(); settled(); assert folder.is_dir() and rpc('get')['total']==0
                assert abs(view()['height']-100)<.5;capture('empty')
                names=['A dawn #1.png','B woods space.png','C sea.png']
                for name,color in zip(names,[(178,98,64),(57,125,98),(68,113,166)]):image_fixture(folder/name,color)
                (folder/'notes.txt').write_text('not an image')
                image_fixture(base/'outside.png',(10,20,30));(folder/'escape.png').symlink_to(base/'outside.png')
                open_picker();wait_for(lambda:rpc('get')['total']==3,'catalog filtering')
                s=settled();assert abs(s['width']-640)<1 and abs(s['height']-112)<.5 and s['images']==5 and s['focused'] and s['legacyControls']==0,s
                assert all(c['visible'] and c['width']==152 and c['height']==92 for c in s['cards']),s
                capture('picker');before_theme=cli('theme','get')
                def preview_matches(offset=0):
                    item=next(card for card in rpc('get')['items'] if card['offset']==offset)
                    return view()['previewSource']==item['url']
                wait_for(preview_matches,'opening previews the centered image')
                wait_for(lambda:(s:=view()).get('desktopImage')==s['previewSource'] and s['desktopOpacity']==1,
                         'decoded wallpaper preview appears')
                qs('preview','1')
                wait_for(lambda:preview_matches(1),'hover previews the thumbnail')
                hovered_url=next(card['url'] for card in rpc('get')['items'] if card['offset']==1)
                wait_for(lambda:view()['mixedPreviewSource']==hovered_url,
                         'image changes crossfade from the already decoded wallpaper')
                assert not marker.exists() and not saved.exists() and cli('theme','get')==before_theme
                rpc('search','SEA')
                wait_for(lambda:rpc('get')['query']=='SEA','case-insensitive picker query')
                assert rpc('get')['total']==1 and rpc('get')['items'][0]['id']==2
                wait_for(preview_matches,'filtered selection replaces the hover preview')
                rpc('search','missing')
                wait_for(lambda:rpc('get')['query']=='missing' and rpc('get')['total']==0,'zero query matches')
                wait_for(lambda:not view()['previewSource'],'empty selection clears the preview')
                wait_for(lambda:not view()['desktopActive'],'closing the preview releases both image frames')
                rpc('search','dawn')
                wait_for(lambda:rpc('get')['query']=='dawn' and rpc('get')['selected']==0,'one query match')
                rpc('search','')
                wait_for(lambda:rpc('get')['total']==3 and rpc('get')['query']=='','clear wallpaper query')
                settled()
                qs('select','2')
                wait_for(lambda:rpc('get')['selected']==2 and rpc('get')['position']==2,'outer thumbnail selects its own image')
                settled()
                qs('select','-2')
                wait_for(lambda:rpc('get')['selected']==0 and rpc('get')['position']==0,'outer thumbnail selection wraps')
                settled()
                if args.native:
                    qs('focusPicker');time.sleep(.2)
                qs('rememberThumbnails')
                qs('browse','1');wait_for(lambda:rpc('get')['position']==1,'forward intent')
                s=wait_for(lambda:current if (current:=view())['position']==1 else None,'carousel snapshot')
                assert s['retainedImages']==4, f"Scrolling rebuilt visible thumbnails: {s['retainedImages']} retained"
                wait_for(preview_matches,'navigation previews the centered image without hover or click')
                wait_for(lambda:0<view()['travel']<1,'animated intermediate position');capture('moving');settled()
                for position in [2,3]:
                    qs('browse','1');wait_for(lambda:rpc('get')['position']==position,'wrap step');settled()
                state=rpc('get');assert state['selected']==0 and state['position']==3 and state['name']==names[0],state
                capture('wrapped');assert not marker.exists() and cli('theme','get')==before_theme,'browsing must not apply or recolor'
                qs('reduceMotion','true');qs('browse','-1');wait_for(lambda:rpc('get')['position']==2,'reverse wrap')
                s=view();assert abs(s['travel']-s['position'])<.002,'reduced motion must snap'
                wait_for(lambda:(s:=view()).get('desktopImage')==s['previewSource'] and s.get('desktopIncoming') is None,
                         'reduced motion snaps the preview swap')
                qs('light');capture('light')
                cli('island','collapsed')
                wait_for(lambda:not view()['desktopActive'],'reduced-motion dismissal releases the preview')
                open_picker();settled()
                qs('browse','1');qs('browse','1')
                wait_for(lambda:rpc('get')['position']==2 and preview_matches(),'rapid navigation keeps the latest selection')
                settled();qs('reduceMotion','false')
                assert cli('ipc','wallpaper','move','2',okay=False).returncode==1
                assert cli('ipc','wallpaper','apply',json.dumps('/tmp/evil.png'),okay=False).returncode==1
                applying_image=next(item['url'] for item in rpc('get')['items'] if item['offset']==0)
                wait_for(lambda:view().get('desktopImage')==applying_image,'selected preview is decoded')
                mode.write_text('fail')
                if args.native: key('Return')
                else: qs('apply')
                wait_for(lambda:rpc('get')['applying'],'apply is pending in the daemon')
                assert cli('ipc','island','get')=='collapsed'
                wait_for(lambda:(s:=gesture())['phase']=='dropping' and s['center']>70,
                         'drop begins even for a failing apply')
                gesture_capture('drop')
                wait_for(lambda:not view()['desktopActive'],'preview clears while the native transition can play')
                pending=rpc('get')
                assert pending['applying'] and pending['applying_url']==applying_image,pending
                impact=wait_for(lambda:s if (s:=gesture())['phase']=='impact' and 0<s['ripple2']<1 else None,
                                'both ripples expand after impact')
                assert 0<impact['ripple1']<1 and abs(impact['center']-impact['targetCenter'])<.5,impact
                assert impact['duration']==2400 and abs(impact['radius']-40)<.01 and not impact['effects'],impact
                gesture_capture('impact')
                wait_for(lambda:(s:=gesture())['phase']=='success' and .55<s['check']<1,
                         'check draws before the rise')
                gesture_capture('check')
                wait_for(lambda:(s:=gesture())['phase']=='breathing' and s['check']==1,
                         'completed checkmark gets its full breath')
                returning = wait_for(lambda:s if (s:=gesture())['phase']=='returning' else None,
                                     'rise follows the completed check stroke')
                assert returning['strokeAtRise']==1 and returning['elapsed']>=1675,returning
                gesture_capture('return')
                wait_for(lambda:rpc('get')['error'] is not None,'failure remains available from IPC')
                wait_for(gesture_finished,'gesture retracts on schedule regardless of the helper result')
                handoff=gesture()
                assert handoff['handoffScaleX']==handoff['handoffScaleY']==1,handoff
                assert cli('ipc','island','get')=='collapsed' and not marker.exists()
                open_picker()
                rpc('search','sea')
                wait_for(lambda:rpc('get')['query']=='sea' and rpc('get')['total']==1,'apply from a filtered catalog')
                settled()
                qs('preview','0')
                before_pick=gesture()
                mode.write_text('success');qs('apply');wait_for(marker.exists,'native apply adapter')
                wait_for(lambda:cli('ipc','island','get')=='collapsed','collapse after success')
                assert json.loads(marker.read_text())==[str(folder/names[2])]
                wait_for(lambda:palette.exists() and (base/'wal/colors.json').exists() and cli('theme','get')!=before_theme,
                         'provider completion publishes the palette')
                recolored=wait_for(lambda:s if (s:=gesture())['active']
                    and s['displayedBg']!=before_pick['displayedBg'] else None,
                    'the active gesture switches to the newly published palette')
                assert recolored['fill']==recolored['islandFill']==recolored['displayedBg']==recolored['liveBg'],recolored
                check=wait_for(lambda:s if (s:=gesture())['phase']=='success' and s['check']>0 else None,
                               'checkmark draws in the updated palette')
                assert check['checkFill']==check['liveFg'],check
                wait_for(gesture_finished,'gesture finishes with the new palette')
                restored=gesture()
                assert restored['displayedBg']==restored['liveBg'],restored
                assert not view()['loaded'] and not view()['previewSource'],'hidden picker and preview must unload'
                good_palette=(base/'wal/colors.json').read_bytes()
                open_picker();wait_for(lambda:rpc('get')['selected']==2,'restore current selection');settled()
                mode.write_text('invalid');qs('apply');wait_for(lambda:rpc('get')['error'] is not None,'invalid generated palette')
                assert (base/'wal/colors.json').read_bytes()==good_palette,'invalid palette must not replace valid colors'
                try:
                    wait_for(gesture_finished,'invalid palette completes the same gesture')
                except AssertionError as error:
                    raise AssertionError(gesture()) from error
                open_picker();settled()
                mode.write_text('slow');qs('apply');wait_for(lambda:rpc('get')['applying'],'pending apply')
                assert cli('ipc','wallpaper','apply',okay=False).returncode==1
                assert cli('ipc','wallpaper','move','1',okay=False).returncode==1
                open_picker();session=rpc('get')['session']
                wait_for(lambda:not rpc('get')['applying'],'late completion')
                assert cli('ipc','island','get')=='wallpaper' and rpc('get')['session']==session,'late completion must not close a newer picker session'
                wait_for(gesture_finished,'finish the slow wallpaper gesture')
                rpc('search','woods')
                rpc('apply')
                wait_for(lambda:(s:=gesture())['phase']=='dropping' and s['center']>80,
                         'drop starts while the first provider call runs')
                open_picker()
                assert rpc('get')['applying']
                rpc('search','dawn')
                rpc('apply')
                queued = wait_for(lambda:(s:=gesture())['retarget'],'a second real pick redirects the first drop')
                assert abs(queued['before']-queued['after'])<.01,queued
                wait_for(lambda:not rpc('get')['applying'],'both serialized provider results')
                assert json.loads(marker.read_text())==[str(folder/names[0])]
                assert saved.read_text().strip()==str(folder/names[0])
                for name in names[:2]:(folder/name).unlink()
                open_picker();wait_for(lambda:rpc('get')['total']==1,'single image');settled();capture('single')
                previous=rpc('get');rpc('move',1);assert rpc('get')==previous and len(previous['items'])==1
                assert view()['canApply'] and view()['cards'][0]['enabled'],view()
                cli('island','collapsed')
                wait_for(gesture_finished,'finish the last wallpaper gesture')
                cli('ipc','motion','set','{"pickDiameter":84}')
                wait_for(lambda:gesture()['diameter']==84,'live wallpaper motion override')
                cli('ipc','motion','reset')
                cli('ipc','island','wallpaper-success')
                wait_for(lambda:(s:=gesture())['phase']=='returning' and s['center']>100,
                         'diagnostic rise')
                cli('ipc','island','wallpaper-success')
                after = wait_for(lambda:s if (s:=gesture())['phase']=='dropping' and s['retarget'] else None,
                                 'second pick retargets the current pose')
                assert after['retarget']['before']>44 and abs(after['retarget']['before']-after['retarget']['after'])<.01,after
                wait_for(gesture_finished,'interrupted gesture returns to idle')
                qs('reduceMotion','true')
                cli('ipc','island','wallpaper-success')
                reduced = wait_for(lambda:s if (s:=gesture())['phase']=='success' else None,
                                   'reduced motion shows a check')
                assert reduced['center'] == 44 and reduced['scaleX']==reduced['scaleY']==1,reduced
                wait_for(gesture_finished,'reduced-motion crossfade completes')
                qs('reduceMotion','false')
                assert cli('ipc','motion','set','{"timeScale":0}',okay=False).returncode==1
                cli('ipc','motion','set','{"timeScale":0.25}')
                slow_started=time.monotonic()
                cli('ipc','island','wallpaper-success')
                wait_for(lambda:(s:=gesture())['active'] and s['rate']==.25 and s['elapsed']>=150,
                         'quarter speed scales the exit and fall')
                wait_for(gesture_finished,'quarter-speed gesture reaches idle',timeout=12)
                slow_duration=time.monotonic()-slow_started
                assert 8.8<slow_duration<11.2,slow_duration
                cli('ipc','motion','reset')
                open_picker();settled()
                if args.measure:
                    open_idle=measure({'daemon':daemon,'qs':qml});cli('island','collapsed');time.sleep(1)
                    closed_idle=measure({'daemon':daemon,'qs':qml});print(json.dumps({'picker_open':open_idle,'collapsed':closed_idle},indent=2))
                    open_picker();settled()
                mode.write_text('hold');qs('apply');wait_for(lambda:(base/'child.pid').exists(),'owned helper descendant')
                child_pid=int((base/'child.pid').read_text());stop(daemon)
                def child_stopped():
                    stat=Path(f'/proc/{child_pid}/stat')
                    try:
                        return stat.read_text().rsplit(')',1)[1].split()[0]=='Z'
                    except FileNotFoundError:
                        return True
                wait_for(child_stopped,'helper process group cleanup')
                logs=(base/'qs.log').read_text();errors=['ReferenceError','TypeError','Error:','Failed to load configuration','Cannot assign','Unable to assign','Binding loop']
                assert not any(e in logs for e in errors),logs
                print('Wallpaper empty/single/catalog filtering, escaped URLs, bounded previews, seamless wrap motion, reduced motion, explicit apply, theme bridge, failures, busy/late completion and process cleanup: passed')
                print(logs)
            except Exception:
                print((base/'daemon.log').read_text())
                print((base/'qs.log').read_text())
                raise
            finally:
                for process in reversed(processes):stop(process)
    print(f'Native captures: {output}' if args.native else 'Software state proof only; use --native for visual captures (rounded image clipping requires RHI).')


if __name__=='__main__':main()
