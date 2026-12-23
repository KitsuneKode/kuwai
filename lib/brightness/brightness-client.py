#!/usr/bin/env python3
"""Small synchronous socket client; keeps Waybar subscribers lightweight."""
import os
import sys


def quick(argv):
    """The keys' way in: one request to a controller already running this very code, with
    none of the imports below. None means nothing was sent and main() does it instead."""
    if len(argv)!=1 or argv[0] not in ('i','d','up','down','toggle'):
        return None
    import hashlib
    import socket
    signature=hashlib.sha256(os.environ.get('HYPRLAND_INSTANCE_SIGNATURE','default').encode()).hexdigest()[:12]
    runtime=os.path.join(os.environ.get('XDG_RUNTIME_DIR',f'/run/user/{os.getuid()}'),f'waybar-brightness-{signature}')
    daemon=os.path.join(os.path.dirname(os.path.realpath(__file__)),'brightness.py')
    sock=socket.socket(socket.AF_UNIX)
    sock.settimeout(25)
    with sock:
        try:
            st=os.stat(runtime)
            if st.st_uid!=os.getuid() or st.st_mode & 0o077:
                return None
            with open(daemon,'rb') as code,open(os.path.join(runtime,'owner')) as owner:
                sha,says=hashlib.sha256(code.read()).hexdigest(),owner.read()
            if f'"{daemon}"' not in says or f'"{sha}"' not in says:
                return None
            sock.connect(os.path.join(runtime,'control.sock'))
        except (OSError,ValueError):
            return None
        reply=b''
        try:
            sock.sendall(b'{"action": "%s"}\n' % argv[0].encode())
            while not reply.endswith(b'\n'):
                part=sock.recv(65536)
                if not part:
                    break
                reply+=part
        except OSError as exc:
            print(f'Brightness: {exc}',file=sys.stderr)
            return 1
    if not reply:
        print('Brightness: Brightness controller closed without a reply',file=sys.stderr)
        return 1
    if b'false' in reply:
        import json
        result=json.loads(reply)
        if result.get('ok') is False:
            print(f"Brightness: {result.get('error','Brightness request failed')}",file=sys.stderr)
            return 1
    return 0


if __name__=='__main__':
    done=quick(sys.argv[1:])
    if done is not None:
        sys.exit(done)

import argparse
import fcntl
import hashlib
import json
from pathlib import Path
import signal
import socket
import subprocess
import time


RESCAN_TIMEOUT=90


def runtime_dir():
    signature=hashlib.sha256(os.environ.get('HYPRLAND_INSTANCE_SIGNATURE','default').encode()).hexdigest()[:12]
    path=Path(os.environ.get('XDG_RUNTIME_DIR',f'/run/user/{os.getuid()}'))/f'waybar-brightness-{signature}'
    path.mkdir(mode=0o700,parents=True,exist_ok=True)
    if path.stat().st_uid!=os.getuid() or path.stat().st_mode & 0o077:
        raise RuntimeError('Brightness runtime directory must be private and owned by this user')
    return path


def code_id(path):
    p=Path(path).resolve()
    try:
        return {'path':str(p),'sha':hashlib.sha256(p.read_bytes()).hexdigest()}
    except OSError:
        return {'path':str(p),'sha':''}


def session_copy(path,root=None):
    root=os.environ.get('KUWAI_ROOT') if root is None else root
    if not root:
        return False
    try:
        return Path(path).resolve().is_relative_to(Path(root).resolve())
    except (OSError,ValueError):
        return False


def stale_daemon(runtime,mine):
    try:
        owner=json.loads((runtime/'owner').read_text())
    except (OSError,ValueError):
        owner=None
    return owner!=mine


def stop_daemon(runtime,proc=Path('/proc')):
    """Ask the controller to end (it restores nothing: levels live in the hardware). Only a
    process of yours whose command line is the controller's is ever signalled."""
    try:
        pid=int((runtime/'pid').read_text().strip())
        if (proc/str(pid)).stat().st_uid!=os.getuid():
            return False
        argv=(proc/str(pid)/'cmdline').read_bytes().split(b'\0')
    except (OSError,ValueError):
        return False
    if pid<=1 or b'--serve' not in argv or not any(a.endswith(b'brightness.py') for a in argv):
        return False
    try:
        os.kill(pid,signal.SIGTERM)
    except OSError:
        return False
    for _ in range(120):
        time.sleep(.025)
        try:
            if (proc/str(pid)/'stat').read_text().rsplit(')',1)[1].split()[0]=='Z':
                return True
        except (OSError,IndexError):
            return True
    return False


def preview_copy(path):
    try:
        parts=Path(path).parts
        return any(parts[i]=='kuwai-preview' and parts[i+1].startswith('build-') for i in range(len(parts)-1))
    except (OSError,ValueError):
        return False


def same_preview_code(runtime,mine):
    try:
        owner=json.loads((runtime/'owner').read_text())
    except (OSError,ValueError):
        return False
    if not isinstance(owner,dict) or not mine.get('sha') or owner.get('sha')!=mine.get('sha'):
        return False
    owner_path=owner.get('path','')
    if preview_copy(owner_path) and code_id(owner_path)!=owner:
        return False
    return preview_copy(owner_path) or preview_copy(mine.get('path',''))


def connect(runtime,timeout=25):
    daemon=Path(__file__).with_name('brightness.py')
    mine=code_id(daemon)
    if (runtime/'pid').exists() and session_copy(daemon) and stale_daemon(runtime,mine) and not same_preview_code(runtime,mine):
        stop_daemon(runtime)

    def open_socket():
        sock=socket.socket(socket.AF_UNIX)
        sock.settimeout(timeout)
        try:
            sock.connect(str(runtime/'control.sock'))
            return sock
        except OSError:
            sock.close()
            raise
    try:
        return open_socket()
    except OSError:
        with (runtime/'service.log').open('ab') as log:
            subprocess.Popen([sys.executable,str(Path(__file__).with_name('brightness.py')),'--serve'],
                             stdin=subprocess.DEVNULL,stdout=log,stderr=log,start_new_session=True,close_fds=True)
    for _ in range(80):
        time.sleep(.025)
        try:
            return open_socket()
        except OSError:
            pass
    raise RuntimeError(f'Brightness controller did not start; see {runtime}/service.log')


def request(runtime,message,timeout=25):
    with connect(runtime,timeout) as sock:
        sock.sendall((json.dumps(message)+'\n').encode())
        with sock.makefile('r') as stream:
            line=stream.readline()
        if not line:
            raise RuntimeError('Brightness controller closed without a reply')
        result=json.loads(line)
        if result.get('ok') is False:
            raise RuntimeError(result.get('error','Brightness request failed'))
        return result


def preset(runtime,output=None,at_cursor=False):
    with (runtime/'menu.lock').open('a') as lock:
        try:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError:
            return
        status=request(runtime,{'action':'status'})
        output=output or request(runtime,{'action':'which','at':'cursor'} if at_cursor else {'action':'which'})['output']
        if output not in status['outputs']:
            raise ValueError('The selected display is disconnected')
        current=status['outputs'][output]['value']
        choices=[f'Current: {current if current is not None else "unknown"}% (keep)',
                 '5%','10%','25%','50%','75%','100%','Increase 5%','Decrease 5%']
        result=subprocess.run(['rofi','-dmenu','-i','-no-custom','-format','i',
                               '-p',f'Brightness · {output}',
                               '-mesg','Choose a preset · Esc keeps the current brightness',
                               '-theme',os.environ.get('ROFI_MENU_STYLE','clipboard')],
                              input='\n'.join(choices)+'\n',stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL,text=True)
        if result.returncode or not result.stdout.strip():
            return
        try:
            index=int(result.stdout.strip())
        except ValueError:
            return
        if not 0<index<len(choices):
            return
        if index<7:
            message={'action':'set','value':int(choices[index][:-1]),'output':output}
        else:
            message={'action':'up' if index==7 else 'down','output':output}
        request(runtime,message)


def circadian(runtime):
    hour = time.localtime().tm_hour
    if 6 <= hour < 19:
        target, low, high = 50, 38, 68
    else:
        target, low, high = 30, 18, 38
    status = request(runtime, {'action': 'status'})
    changed = {}
    for output, info in (status.get('outputs') or {}).items():
        val = info.get('value')
        if val is None or val < low or val > high:
            request(runtime, {'action': 'set', 'value': target, 'output': output})
            changed[output] = target
    return {'hour': hour, 'target': target, 'changed': changed}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',nargs='?',default='which',choices=['i','d','up','down','set','which','view','toggle','watch','refresh','status','rescan','preset','socket','circadian'])
    parser.add_argument('value',nargs='?',type=int)
    parser.add_argument('--output')
    parser.add_argument('--part')
    parser.add_argument('--at-cursor',action='store_true',help='target the screen under the pointer (Waybar click/scroll)')
    args=parser.parse_args()
    try:
        runtime=runtime_dir()
        if args.action=='preset':
            preset(runtime,args.output,args.at_cursor)
            return 0
        if args.action=='circadian':
            print(json.dumps(circadian(runtime)))
            return 0
        if args.action=='socket':
            with connect(runtime):
                pass
            print(runtime/'control.sock')
            return 0
        message={'action':args.action}
        if args.output:message['output']=args.output
        if args.part:message['part']=args.part
        if args.at_cursor:message['at']='cursor'
        if args.value is not None:message['value']=args.value
        if args.action=='watch':
            with connect(runtime) as sock:
                sock.settimeout(None)
                sock.sendall((json.dumps(message)+'\n').encode())
                with sock.makefile('r') as stream:
                    for line in stream:
                        result=json.loads(line)
                        if result.get('ok') is False:
                            raise RuntimeError(result.get('error','Brightness request failed'))
                        print(line.strip(),flush=True)
        else:
            result=request(runtime,message,RESCAN_TIMEOUT if args.action=='rescan' else 25)
            if args.action=='which':print(result['output'])
            elif args.action in ('status','rescan'):print(json.dumps(result))
        return 0
    except (RuntimeError,ValueError,OSError) as exc:
        if args.action=='watch':
            print(json.dumps({'text':'󰃟 —','tooltip':str(exc),'class':['brightness-error']}),flush=True)
        else:
            print(f'Brightness: {exc}',file=sys.stderr)
        return 1
    except (KeyboardInterrupt,BrokenPipeError):
        return 0


if __name__=='__main__':sys.exit(main())
