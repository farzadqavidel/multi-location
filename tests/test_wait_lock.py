#!/usr/bin/env python3
"""Real flock and PTY: queue additions, report owner, and start after release."""
import fcntl, os, pty, select, shutil, signal, tempfile, time
from pathlib import Path
root=Path(tempfile.mkdtemp(prefix='node-lock-queue-'));lock=root/'node.lock'; output=root/'created'
app=Path(__file__).resolve().parents[1]/'bash.sh'
held=open(lock,'w');fcntl.flock(held,fcntl.LOCK_EX|fcntl.LOCK_NB)
pid,fd=pty.fork()
if pid==0:
    held.close()
    env=os.environ.copy();env.update(NODE_APP_LOCK_FILE=str(lock),TERM='xterm')
    os.execve('/bin/bash',['bash','-c','source "$1"; run_locked_wait touch "$2"','_',str(app),str(output)],env)

def until(needle,timeout=12):
    data=b'';end=time.monotonic()+timeout
    while needle not in data:
        left=end-time.monotonic()
        if left<=0: raise AssertionError('timeout: '+repr(data))
        if select.select([fd],[],[],left)[0]:
            chunk=os.read(fd,4096)
            if not chunk: break
            data+=chunk
    assert needle in data,repr(data)
    return data
try:
    out=until(b'Press Ctrl+C to cancel waiting.')
    assert b'Waiting automatically' in out
    assert ('PID %d' % os.getpid()).encode() in out, out
    assert not output.exists()
    fcntl.flock(held,fcntl.LOCK_UN);held.close()
    until(b'Lock acquired.')
    _,status=os.waitpid(pid,0);assert os.waitstatus_to_exitcode(status)==0
    assert output.exists()
    print('Interactive addition waits safely, identifies owner and resumes automatically: PASS')
finally:
    try: held.close()
    except OSError: pass
    try: os.kill(pid,signal.SIGKILL)
    except ProcessLookupError: pass
    try: os.waitpid(pid,os.WNOHANG)
    except ChildProcessError: pass
    os.close(fd);shutil.rmtree(root,ignore_errors=True)

# A stopped holder must be reported, not killed or bypassed.
root=Path(tempfile.mkdtemp(prefix='node-stopped-lock-')); lock=root/'node.lock'; output=root/'created'
read_end,write_end=os.pipe()
holder=os.fork()
if holder==0:
    os.close(read_end)
    with open(lock,'w') as f:
        fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
        os.write(write_end,b'1'); os.close(write_end)
        os.kill(os.getpid(),signal.SIGSTOP)
    os._exit(0)
os.close(write_end); assert os.read(read_end,1)==b'1'; os.close(read_end)
os.waitpid(holder,os.WUNTRACED)
pid,fd=pty.fork()
if pid==0:
    env=os.environ.copy();env.update(NODE_APP_LOCK_FILE=str(lock),TERM='xterm')
    os.execve('/bin/bash',['bash','-c','source "$1"; run_locked_wait touch "$2"','_',str(app),str(output)],env)
try:
    out=until(b'Press Ctrl+C to cancel waiting.')
    assert b'The owner is stopped' in out, out
    assert not output.exists()
    os.kill(holder,signal.SIGCONT);os.waitpid(holder,0);holder=None
    until(b'Lock acquired.')
    _,status=os.waitpid(pid,0);assert os.waitstatus_to_exitcode(status)==0 and output.exists()
    print('Stopped lock owner reported without termination or bypass: PASS')
finally:
    if holder is not None:
        try: os.kill(holder,signal.SIGKILL); os.waitpid(holder,0)
        except (ProcessLookupError,ChildProcessError): pass
    try: os.kill(pid,signal.SIGKILL)
    except ProcessLookupError: pass
    try: os.waitpid(pid,os.WNOHANG)
    except ChildProcessError: pass
    os.close(fd);shutil.rmtree(root,ignore_errors=True)
