#!/usr/bin/env python3
"""Real tmux PTY regression: a second client sees the same live submenu."""
import errno, os, pty, select, shutil, signal, subprocess, sys, tempfile, time
from pathlib import Path

if not shutil.which('tmux'):
    print('tmux not installed; live menu session test SKIPPED')
    sys.exit(0)
root=Path(tempfile.mkdtemp(prefix='node-app-session-test-'))
socket='node-test-'+str(os.getpid())
app=root/'node-app'; shutil.copy2(Path(__file__).resolve().parents[1]/'bash.sh',app); app.chmod(0o755)
env=os.environ.copy(); env.update(TERM='xterm', NODE_APP_TMUX_SOCKET=socket, TA_BASE_DIR=str(root/'etc'), TA_DATA_DIR=str(root/'data'))
children=[]

def spawn():
    pid,fd=pty.fork()
    if pid==0:
        os.execve(str(app),[str(app)],env)
    children.append((pid,fd)); return pid,fd

def until(fd, pattern, timeout=25):
    data=b''; end=time.monotonic()+timeout
    while pattern not in data:
        left=end-time.monotonic()
        if left<=0: raise AssertionError('timeout waiting for '+repr(pattern)+'; output '+repr(data[-800:]))
        if not select.select([fd],[],[],left)[0]: continue
        try: chunk=os.read(fd,65536)
        except OSError as exc:
            if exc.errno==errno.EIO: break
            raise
        if not chunk: break
        data+=chunk
    if pattern not in data: raise AssertionError('missing '+repr(pattern)+'; output '+repr(data[-800:]))
    return data

def wait_exit(pid,timeout=10):
    end=time.monotonic()+timeout
    while time.monotonic()<end:
        done,status=os.waitpid(pid,os.WNOHANG)
        if done: return os.waitstatus_to_exitcode(status)
        time.sleep(0.05)
    raise AssertionError('client did not detach or exit')

try:
    first,first_fd=spawn(); until(first_fd,b'Enter choice [0-9]:')
    status=subprocess.check_output(['tmux','-L',socket,'show-options','-v','-t','manager','status'],env=env,text=True).strip()
    assert status == 'off', 'tmux status bar must be hidden'
    os.write(first_fd,b'6\n'); until(first_fd,b'Live Monitoring Active')
    second,second_fd=spawn(); until(second_fd,b'Live Monitoring Active')
    assert wait_exit(first)==0, 'first client did not detach cleanly'
    os.write(second_fd,b'x'); until(second_fd,b'Enter choice [0-9]:')
    # VSUSP is disabled in the private pane; Ctrl-Z must not suspend the menu.
    os.write(second_fd,b'\x1a\n')
    time.sleep(0.2)
    pane_pid=subprocess.check_output(['tmux','-L',socket,'display-message','-p','-t','manager','#{pane_pid}'],env=env,text=True).strip()
    state=subprocess.check_output(['ps','-o','stat=','-p',pane_pid],text=True).strip()
    assert not state.startswith('T'), 'menu became stopped after Ctrl-Z'
    os.write(second_fd,b'0\n'); assert wait_exit(second)==0
    print('Real tmux: reconnect, single client and Ctrl-Z protection test PASS')
finally:
    subprocess.run(['tmux','-L',socket,'kill-server'],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    for pid,fd in children:
        try: os.kill(pid,signal.SIGKILL)
        except ProcessLookupError: pass
        try: os.waitpid(pid,os.WNOHANG)
        except ChildProcessError: pass
        os.close(fd)
    shutil.rmtree(root,ignore_errors=True)
