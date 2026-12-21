#!/usr/bin/env python3
"""Lock UI uses real processes, locks, stopped shells and pidfd signaling."""
import builtins, fcntl, io, os, signal, subprocess, tempfile, time, unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch
source=Path(__file__).resolve().parents[1].joinpath('bash.sh').read_text()
code=source.split("<<'NODE_APP_LOCK_PY'\n",1)[1].split('\nNODE_APP_LOCK_PY\n',1)[0]
ns={'__name__':'lock_test'}
exec(compile(code,'embedded-lock-ui','exec'),ns)

class LockUI(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name);self.lock=self.root/'node.lock';self.app=self.root/'node-app'
        self.app.write_text('#!/bin/bash\nexec 9>"$1"\nflock -n 9 || exit 1\necho READY\nwhile :; do :; done\n')
        self.app.chmod(0o755);self.holders=[]
    def tearDown(self):
        for p in self.holders:
            if p.poll() is None:
                p.kill();p.wait(timeout=5)
            if p.stdout: p.stdout.close()
    def holder(self,stopped=False):
        p=subprocess.Popen(['/bin/bash',str(self.app),str(self.lock)],stdout=subprocess.PIPE,text=True)
        self.holders.append(p);self.assertEqual(p.stdout.readline().strip(),'READY')
        if stopped:
            os.kill(p.pid,signal.SIGSTOP)
            for _ in range(100):
                if ns['proc_info'](p.pid)['state']=='T': break
                time.sleep(.01)
            self.assertEqual(ns['proc_info'](p.pid)['state'],'T')
        return p
    def run_menu(self,answers):
        with patch.dict(os.environ,{'NODE_APP_LOCK_PATH':str(self.lock)}), \
             patch.object(builtins,'input',side_effect=answers), redirect_stdout(io.StringIO()) as out:
            ns['main']()
        return out.getvalue()
    def test_free_lock_and_refresh(self):
        out=self.run_menu(['1','0']);self.assertEqual(out.count('Status: FREE'),2)
    def test_running_holder_cannot_be_stopped(self):
        p=self.holder();out=self.run_menu(['2',str(p.pid),'0'])
        self.assertIn('Not an eligible stopped node-app',out);self.assertIsNone(p.poll())
    def test_cancel_never_stops_stopped_session(self):
        p=self.holder(stopped=True);out=self.run_menu(['2',str(p.pid),'no','0'])
        self.assertIn('Cancelled.',out);self.assertIsNone(p.poll())
        self.assertFalse(ns['status'](str(self.lock))[0])
    @unittest.skipUnless(hasattr(os,'pidfd_open') and hasattr(signal,'pidfd_send_signal'),'pidfd required')
    def test_explicit_confirmation_closes_stopped_shell_and_releases_lock(self):
        p=self.holder(stopped=True);out=self.run_menu(['2',str(p.pid),'CLOSE '+str(p.pid),'0'])
        p.wait(timeout=5)
        self.assertEqual(p.returncode,-signal.SIGKILL)
        self.assertIn('Termination requested',out)
        self.assertTrue(ns['status'](str(self.lock))[0])
    def test_stopped_non_node_app_is_ineligible(self):
        p=self.holder(stopped=True);items=ns['snapshot']();info=items[p.pid];st=os.stat(self.lock)
        self.assertTrue(ns['eligible'](info,items,st))
        modified=dict(info,cmd=[b'/bin/bash',b'/tmp/unrelated'])
        self.assertFalse(ns['eligible'](modified,items,st))
    def test_live_child_blocks_termination(self):
        p=self.holder(stopped=True);items=ns['snapshot']();info=items[p.pid];st=os.stat(self.lock)
        fake=dict(info,pid=999999,ppid=p.pid,state='S')
        items[fake['pid']]=fake
        self.assertFalse(ns['eligible'](info,items,st))

if __name__=='__main__':unittest.main()
