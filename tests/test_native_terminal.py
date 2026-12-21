#!/usr/bin/env python3
"""The interactive menu stays in the original terminal without clearing history."""
import errno, os, pty, select, shutil, signal, tempfile, time
from pathlib import Path

root=Path(tempfile.mkdtemp(prefix='node-native-terminal-'))
app=root/'node-app'; shutil.copy2(Path(__file__).resolve().parents[1]/'bash.sh',app); app.chmod(0o755)
env=os.environ.copy(); env.update(TERM='xterm', TA_BASE_DIR=str(root/'etc'), TA_DATA_DIR=str(root/'data'), PATH='/usr/bin:/bin')
pid,fd=pty.fork()
if pid==0: os.execve(str(app),[str(app)],env)

def until(pattern):
    data=b''; end=time.monotonic()+20
    while pattern not in data:
        left=end-time.monotonic()
        if left<=0: raise AssertionError('timeout; got '+repr(data[-500:]))
        if not select.select([fd],[],[],left)[0]: continue
        try: chunk=os.read(fd,65536)
        except OSError as exc:
            if exc.errno==errno.EIO: break
            raise
        if not chunk: break
        data+=chunk
    assert pattern in data, repr(data[-500:])
    assert b'\x1b[2J' not in data and b'\x1b[3J' not in data, 'screen or scrollback erased'
    assert b'\x1b[?1049h' not in data, 'alternate screen entered'
    return data
try:
    until(b'Enter choice [0-10]:')
    os.write(fd,b'\n'); until(b'Enter choice [0-10]:')
    os.write(fd,b'0\n'); _,status=os.waitpid(pid,0); assert os.waitstatus_to_exitcode(status)==0
    print('Native terminal and preserved scrollback test PASS')
finally:
    try: os.kill(pid,signal.SIGKILL)
    except ProcessLookupError: pass
    try: os.waitpid(pid,os.WNOHANG)
    except ChildProcessError: pass
    os.close(fd); shutil.rmtree(root,ignore_errors=True)
