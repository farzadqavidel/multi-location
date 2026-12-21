#!/usr/bin/env python3
"""Exercise token masking on a real pseudo-terminal; never use real tokens."""
import errno, os, pty, select, signal, sys, termios, time
from pathlib import Path

root=Path(__file__).resolve().parents[1]
pid,fd=pty.fork()
if pid==0:
    try:
        source=(root/'bash.sh').read_text(encoding='utf-8')
        code=source.split("<<'NODE_APP_XUI_PY'\n",1)[1].split('\nNODE_APP_XUI_PY\n',1)[0]
        ns={'__name__':'xui_test'}
        exec(compile(code,'embedded-xui','exec'),ns)
        sys.stdin=open('/dev/tty','r',encoding='utf-8',errors='replace')
        value=ns['read_secret']('Token: ')
        print('CHECK_OK' if value=='sec12' else 'CHECK_BAD',flush=True)
        input('NEXT> ')
        os._exit(0)
    except BaseException:
        os._exit(1)

def until(pattern, timeout=10):
    data=b''; end=time.monotonic()+timeout
    while pattern not in data:
        left=end-time.monotonic()
        if left<=0: raise AssertionError('timed out waiting for '+repr(pattern))
        if not select.select([fd],[],[],left)[0]: continue
        try: chunk=os.read(fd,4096)
        except OSError as exc:
            if exc.errno==errno.EIO: break
            raise
        if not chunk: break
        data+=chunk
    if pattern not in data: raise AssertionError('missing '+repr(pattern)+' in '+repr(data))
    return data

try:
    until(b'Token: ')
    os.write(fd,b'sec1x\x7f2\n')
    output=until(b'NEXT> ')
    assert b'CHECK_OK' in output,output
    assert b'sec1' not in output,output
    assert output.count(b'*')==6,output
    assert termios.tcgetattr(fd)[3] & termios.ECHO, 'terminal echo was not restored'
    os.write(fd,b'0\n')
    _,status=os.waitpid(pid,0)
    assert os.waitstatus_to_exitcode(status)==0,status
    print('Pseudo-terminal token masking and echo restoration test PASS')
finally:
    try: os.kill(pid,signal.SIGKILL)
    except ProcessLookupError: pass
    try: os.waitpid(pid,os.WNOHANG)
    except ChildProcessError: pass
    os.close(fd)
