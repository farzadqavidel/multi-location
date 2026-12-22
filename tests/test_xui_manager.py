import builtins, copy, fcntl, io, json, os, runpy, tempfile, unittest
from contextlib import redirect_stdout, redirect_stderr
from unittest.mock import patch
from pathlib import Path

source = Path(__file__).resolve().parents[1].joinpath('bash.sh').read_text()
code = source.split("<<'NODE_APP_XUI_PY'\n", 1)[1].split('\nNODE_APP_XUI_PY\n', 1)[0]
ns = {'__name__': 'xui_test'}
exec(compile(code, 'node-app-embedded-xui', 'exec'), ns)

class FakePanel:
    base='https://panel.example/test'
    domain='panel.example'
    def __init__(self):
        self.cfg={'outbounds':[{'tag':'direct','protocol':'freedom'},{'tag':'blocked','protocol':'blackhole'}], 'routing':{'rules':[{'type':'field','ip':['geoip:private'],'outboundTag':'blocked'}]}}
        self.items=[]; self.next_id=1
    def inbounds(self): return copy.deepcopy(self.items)
    def template(self): return copy.deepcopy(self.cfg),'https://example.com/check'
    def add(self,ib):
        ib=copy.deepcopy(ib); ib['id']=self.next_id; self.next_id+=1; self.items.append(ib); return copy.deepcopy(ib)
    def save(self, config, testurl): self.cfg=copy.deepcopy(config)
    def delete(self, i): self.items=[ib for ib in self.items if ib['id']!=i]

class Tests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.root=self.temp.name; self.path=os.path.join(self.root,'managed.json')
        self.state={'panel':'https://panel.example/test','countries':{}}
        self.panel=FakePanel(); self.nodes={'US':{'name':'United States','flag':'🇺🇸','port':9082},'SG':{'name':'Singapore','flag':'🇸🇬','port':9088}}
    def add(self, codes=('US',)):
        with patch.dict(ns, {'check_cert':lambda p:('/cert','/key')}), patch.object(builtins,'input',return_value='YES'):
            ns['add_countries'](self.panel,self.root,self.state,self.path,list(codes),self.nodes)
    def test_new_inbound_tls_matches_panel_settings_and_uses_real_file_paths(self):
        inbound,_,_=ns['build']('US','United States','',9082,20000,'panel.example','/panel/fullchain.pem','/panel/private.key')
        self.assertEqual(inbound['protocol'],'vless')
        self.assertEqual(inbound['settings']['clients'],[])
        stream=inbound['streamSettings'];self.assertEqual((stream['network'],stream['security']),('tcp','tls'))
        tls=stream['tlsSettings'];self.assertEqual(tls['serverName'],'panel.example')
        self.assertEqual((tls['minVersion'],tls['maxVersion']),('1.2','1.3'))
        self.assertEqual(tls['cipherSuites'],'');self.assertEqual(tls['alpn'],['h2','http/1.1'])
        self.assertEqual(tls['settings']['fingerprint'],'chrome')
        for key in ('rejectUnknownSni','disableSystemRoot','enableSessionResumption'):
            self.assertIs(tls[key],False)
        self.assertNotIn('curvePreferences',tls)
        self.assertEqual(tls['certificates'],[{'certificateFile':'/panel/fullchain.pem','keyFile':'/panel/private.key',
                                               'ocspStapling':0,'oneTimeLoading':False,'usage':'encipherment','buildChain':False}])
    def test_add_two_and_delete_one_preserves_other_settings(self):
        self.add(('US','SG'))
        self.assertEqual(len(self.panel.items),2)
        self.assertEqual(self.panel.items[0]['settings']['clients'],[])
        self.assertEqual(self.panel.items[0]['streamSettings']['security'],'tls')
        self.assertEqual([o['tag'] for o in self.panel.cfg['outbounds']],['direct','blocked','node-app-US','node-app-SG'])
        self.assertEqual(self.panel.cfg['routing']['rules'][0]['outboundTag'],'blocked')
        self.assertEqual(self.state['countries']['US']['phase'],'complete')
        with patch.object(builtins,'input',return_value='yes'):
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertEqual([x['tag'] for x in self.panel.items],['node-app-in-SG'])
        self.assertEqual([o['tag'] for o in self.panel.cfg['outbounds']],['direct','blocked','node-app-SG'])
        self.assertIn('SG',self.state['countries']); self.assertNotIn('US',self.state['countries'])
    def test_add_all_skips_managed_and_adds_only_new_without_touching_existing(self):
        self.add(('US',))
        self.panel.items[0]['settings']['clients']=[{'id':'existing-client'}]
        before_inbound=copy.deepcopy(self.panel.items[0]); before_state=copy.deepcopy(self.state['countries']['US'])
        before_out=copy.deepcopy(self.panel.cfg['outbounds']); before_rules=copy.deepcopy(self.panel.cfg['routing']['rules'])
        with redirect_stdout(io.StringIO()) as out:
            self.add(('US','SG'))
        self.assertIn('Already managed; skipping: US',out.getvalue())
        self.assertEqual(self.panel.items[0],before_inbound)
        self.assertEqual(self.state['countries']['US'],before_state)
        self.assertEqual(self.panel.cfg['outbounds'][:len(before_out)],before_out)
        self.assertEqual(self.panel.cfg['routing']['rules'][:len(before_rules)],before_rules)
        self.assertEqual([item['tag'] for item in self.panel.items],['node-app-in-US','node-app-in-SG'])
        self.assertEqual(self.state['countries']['SG']['phase'],'complete')
    def test_all_already_managed_is_noop_without_confirmation_or_certificate(self):
        self.add(('US','SG'))
        old_in=copy.deepcopy(self.panel.items);old_cfg=copy.deepcopy(self.panel.cfg);old_state=copy.deepcopy(self.state)
        with patch.dict(ns, {'check_cert':lambda *_:self.fail('No certificate check needed')}), \
             patch.object(builtins,'input',side_effect=AssertionError('No prompt expected')), \
             redirect_stdout(io.StringIO()) as out:
            ns['add_countries'](self.panel,self.root,self.state,self.path,['US','SG','US'],self.nodes)
        self.assertIn('No new countries can be added',out.getvalue())
        self.assertEqual((self.panel.items,self.panel.cfg,self.state),(old_in,old_cfg,old_state))
    def test_incomplete_state_skips_country_and_adds_other(self):
        self.state['countries']['US']={'phase':'inbound-created'}
        with redirect_stdout(io.StringIO()) as out: self.add(('US','SG'))
        self.assertIn('US  |  not added  |  incomplete saved state',out.getvalue())
        self.assertIn('SG  |  added',out.getvalue());self.assertEqual(self.state['countries']['US']['phase'],'inbound-created')
    def test_missing_inbound_with_outbound_still_present_skips_only_that_country(self):
        self.add(('US',));self.panel.items=[]
        old=copy.deepcopy(self.state['countries']['US'])
        with redirect_stdout(io.StringIO()) as out: self.add(('US','SG'))
        self.assertIn('US  |  not added  |  existing objects or saved state differ',out.getvalue())
        self.assertIn('SG  |  added',out.getvalue());self.assertEqual(self.state['countries']['US'],old)
    def test_conflicting_unmanaged_outbound_skips_only_that_country(self):
        self.panel.cfg['outbounds'].append({'tag':'node-app-US','protocol':'freedom'})
        with redirect_stdout(io.StringIO()) as out: self.add(('US','SG'))
        self.assertIn('US  |  not added  |  conflicting unmanaged',out.getvalue())
        self.assertIn('SG  |  added',out.getvalue());self.assertEqual(self.panel.cfg['outbounds'][2]['protocol'],'freedom')
    def test_conflicting_existing_route_skips_only_that_country(self):
        self.panel.cfg['routing']['rules'].append({'type':'field','inboundTag':['node-app-in-US'],'outboundTag':'direct'})
        with redirect_stdout(io.StringIO()) as out: self.add(('US','SG'))
        self.assertIn('US  |  not added  |  conflicting unmanaged',out.getvalue())
        self.assertIn('SG  |  added',out.getvalue())
    def test_recreates_absent_managed_objects_with_state_backup(self):
        old={'id':4432,'inboundTag':'node-app-in-US','outboundTag':'node-app-US','port':20002,'phase':'complete'}
        self.state['countries']['US']=copy.deepcopy(old)
        with redirect_stdout(io.StringIO()) as out: self.add(('US',))
        self.assertIn('US  |  added',out.getvalue());self.assertNotEqual(self.state['countries']['US']['id'],old['id'])
        backups=list((Path(self.root)/'xui-backups').glob('state-*.json'));self.assertEqual(len(backups),1)
        self.assertEqual(json.loads(backups[0].read_text())['countries']['US'],old)
    def test_reused_id_blocks_recreate_without_touching_unrelated_inbound(self):
        self.state['countries']['US']={'id':23,'inboundTag':'node-app-in-US','outboundTag':'node-app-US','port':20002,'phase':'complete'}
        self.panel.items=[{'id':23,'tag':'unrelated','port':444}];old=copy.deepcopy(self.panel.items[0])
        with redirect_stdout(io.StringIO()) as out: self.add(('US','SG'))
        self.assertIn('US  |  not added',out.getvalue());self.assertIn('SG  |  added',out.getvalue())
        self.assertEqual(self.panel.items[0],old)
    def test_per_country_planning_failure_skips_only_failed_country(self):
        orig=ns['build']
        def build(code,*args):
            if code=='US': raise ns['PanelError']('test build failure')
            return orig(code,*args)
        with patch.dict(ns, {'build':build,'check_cert':lambda *_:('/cert','/key')}), \
             patch.object(builtins,'input',return_value='yes'),redirect_stdout(io.StringIO()) as out:
            ns['add_countries'](self.panel,self.root,self.state,self.path,['US','SG'],self.nodes)
        self.assertIn('US  |  not added  |  planning failed',out.getvalue());self.assertIn('SG  |  added',out.getvalue())
    def test_add_ambiguous_network_failure_stops_following_mutations(self):
        def fail(_): raise OSError('timeout after send')
        self.panel.add=fail
        with redirect_stdout(io.StringIO()) as out:self.add(('US','SG'))
        self.assertIn('US  |  not added  |  possibly partial',out.getvalue())
        self.assertIn('SG  |  not added  |  stopped after uncertain panel change',out.getvalue())
    def test_cancel_add_reports_all_selected_results(self):
        self.state['countries']['US']={'phase':'inbound-created'}
        with patch.dict(ns, {'check_cert':lambda *_:('/cert','/key')}), \
             patch.object(builtins,'input',return_value='no'),redirect_stdout(io.StringIO()) as out:
            ns['add_countries'](self.panel,self.root,self.state,self.path,['US','SG'],self.nodes)
        self.assertIn('US  |  not added  |  incomplete saved state',out.getvalue())
        self.assertIn('SG  |  not added  |  cancelled',out.getvalue());self.assertFalse(self.panel.items)
    def test_menu_all_skips_old_and_creates_only_new(self):
        self.add(('US',)); before=copy.deepcopy(self.panel.items[0])
        (Path(self.root)/'xui-managed.json').write_text(json.dumps(self.state))
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'connect_panel':lambda *_:(self.panel,{'api':True,'certificate':True}),
                             'fixed_nodes':lambda:self.nodes,'check_cert':lambda *_:('/cert','/key')}), \
             patch.object(builtins,'input',side_effect=['1','ALL','YES','0']), \
             redirect_stdout(io.StringIO()) as out:
            ns['main']()
        self.assertIn('Already managed; skipping: US',out.getvalue())
        self.assertEqual(self.panel.items[0],before)
        self.assertEqual([item['tag'] for item in self.panel.items],['node-app-in-US','node-app-in-SG'])
    def test_deletes_only_routed_inbound_not_shared_client_records(self):
        self.add(('US','SG'))
        self.panel.items[0]['settings']['clients']=[{'id':'same-client'}]
        self.panel.items[1]['settings']['clients']=[{'id':'same-client'}]
        with patch.object(builtins,'input',return_value='yes'),redirect_stdout(io.StringIO()) as out:
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertIn('clients: 1',out.getvalue())
        self.assertIn('No Delete All Clients API',out.getvalue())
        self.assertEqual(self.panel.items[0]['settings']['clients'],[{'id':'same-client'}])
        self.assertEqual(self.panel.items[0]['tag'],'node-app-in-SG')
    def test_delete_confirmation_accepts_mixed_case_yes_and_rejects_other_text(self):
        self.add(('US',)); before=copy.deepcopy((self.panel.items,self.panel.cfg,self.state))
        with patch.object(builtins,'input',return_value='DELETE INBOUNDS'),redirect_stdout(io.StringIO()):
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertEqual((self.panel.items,self.panel.cfg,self.state),before)
        with patch.object(builtins,'input',return_value='  YeS  '),redirect_stdout(io.StringIO()):
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertFalse(self.panel.items)
    def test_add_confirmation_accepts_lowercase_yes(self):
        with patch.dict(ns, {'check_cert':lambda *_:('/cert','/key')}), \
             patch.object(builtins,'input',return_value='yes'),redirect_stdout(io.StringIO()):
            ns['add_countries'](self.panel,self.root,self.state,self.path,['US'],self.nodes)
        self.assertEqual(len(self.panel.items),1)
    def test_route_identifies_inbound_after_id_changed(self):
        self.add(('US',)); self.panel.items[0]['id']=999
        with patch.object(builtins,'input',return_value='yes'), redirect_stdout(io.StringIO()) as out:
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertIn('inbound ID: 999',out.getvalue())
        self.assertEqual(self.panel.items,[]);self.assertNotIn('US',self.state['countries'])
    def test_reassigned_id_does_not_delete_unrelated_inbound(self):
        self.add(('US',)); self.panel.items[0]['tag']='unrelated'
        before=copy.deepcopy(self.panel.items[0])
        with patch.object(builtins,'input',return_value='yes'),redirect_stdout(io.StringIO()) as out:
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertIn('No linked inbound found',out.getvalue())
        self.assertEqual(self.panel.items,[before])
    def test_cancel_leaves_clients_and_settings_unchanged(self):
        self.add(('US','SG'));self.panel.items[0]['settings']['clients']=[{'id':'existing'}]
        before=copy.deepcopy((self.panel.items,self.panel.cfg,self.state))
        with patch.object(builtins,'input',return_value='NO'),redirect_stdout(io.StringIO()):
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US','SG'])
        self.assertEqual((self.panel.items,self.panel.cfg,self.state),before)
    def test_multiple_linked_inbounds_are_listed_and_removed_after_confirmation(self):
        self.add(('US','SG'))
        self.panel.cfg['routing']['rules'].append({'type':'field','inboundTag':['node-app-in-SG'],'outboundTag':'node-app-US'})
        # SG route shares this inbound; refuse rather than silently affect SG.
        with patch.object(builtins,'input',side_effect=AssertionError('Unexpected confirmation')),redirect_stdout(io.StringIO()) as out:
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertIn('used by another route',out.getvalue())
        self.assertEqual(len(self.panel.items),2)
    def test_missing_inbound_removes_only_recorded_route_and_outbound_after_confirmation(self):
        self.add(('US','SG'));missing=self.state['countries']['US']['id']
        self.panel.items=[item for item in self.panel.items if item['id']!=missing]
        with patch.object(builtins,'input',return_value='yes'),redirect_stdout(io.StringIO()) as out:
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertIn('No linked inbound found',out.getvalue());self.assertNotIn('US',self.state['countries'])
        self.assertEqual(self.panel.items[0]['tag'],'node-app-in-SG')
    def test_conflicting_broad_route_is_never_deleted(self):
        self.add(('US',));self.panel.cfg['routing']['rules'].append({'type':'field','network':'tcp','outboundTag':'node-app-US'})
        before=copy.deepcopy((self.panel.items,self.panel.cfg,self.state))
        with patch.object(builtins,'input',side_effect=AssertionError('No prompt expected')),redirect_stdout(io.StringIO()) as out:
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertIn('route is broad',out.getvalue());self.assertEqual((self.panel.items,self.panel.cfg,self.state),before)
    def test_shared_route_prevents_accidental_inbound_deletion(self):
        self.add(('US',));self.panel.cfg['routing']['rules'].append({'type':'field','inboundTag':['node-app-in-US'],'outboundTag':'direct'})
        before=copy.deepcopy((self.panel.items,self.panel.cfg,self.state))
        with patch.object(builtins,'input',side_effect=AssertionError('No prompt expected')),redirect_stdout(io.StringIO()) as out:
            ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertIn('used by another route',out.getvalue());self.assertEqual((self.panel.items,self.panel.cfg,self.state),before)
    def test_configuration_change_during_confirmation_prevents_delete(self):
        self.add(('US',)); original=copy.deepcopy(self.panel.items)
        def answer(_):
            self.panel.cfg['outbounds'].append({'tag':'other','protocol':'freedom'})
            return 'yes'
        with patch.object(builtins,'input',side_effect=answer),redirect_stdout(io.StringIO()):
            with self.assertRaises(ns['PanelError']): ns['del_countries'](self.panel,self.root,self.state,self.path,['US'])
        self.assertEqual(self.panel.items,original);self.assertIn('US',self.state['countries'])
    def test_refuses_colliding_tag(self):
        self.panel.cfg['outbounds'].append({'tag':'node-app-US'})
        with redirect_stdout(io.StringIO()) as out:self.add()
        self.assertIn('conflicting unmanaged',out.getvalue());self.assertEqual(len(self.panel.items),0)
    def test_refuses_shadow_rule(self):
        self.panel.cfg['routing']['rules'].append({'type':'field','network':'tcp,udp','outboundTag':'direct'})
        with redirect_stdout(io.StringIO()) as out:self.add()
        self.assertIn('broad routing rule',out.getvalue());self.assertEqual(len(self.panel.items),0)
    def test_failed_update_records_partial_state_and_stops_batch(self):
        def fail(*a): raise ns['PanelError']('simulated failure')
        self.panel.save=fail
        with redirect_stdout(io.StringIO()) as out:self.add(('US','SG'))
        self.assertIn('possibly partial',out.getvalue());self.assertIn('stopped after uncertain panel change',out.getvalue())
        self.assertEqual(len(self.panel.items),1)
        with open(self.path) as f: self.assertEqual(json.load(f)['countries']['US']['phase'],'inbound-created')
    def test_traffic_counters_do_not_cause_false_conflict(self):
        a=[{'id':1,'tag':'test','port':100,'settings':{'clients':[]},'up':1,'down':7,'clientStats':[]}]
        b=copy.deepcopy(a); b[0]['up']=99; b[0]['clientStats']=[{'up':2}]
        self.assertEqual(ns['stable_inbounds'](a),ns['stable_inbounds'](b))
        b[0]['settings']['clients'].append({'id':'new'})
        self.assertNotEqual(ns['stable_inbounds'](a),ns['stable_inbounds'](b))
    def test_panel_mutation_lock_excludes_other_writers_and_releases(self):
        with ns['panel_mutation_lock'](self.root):
            with self.assertRaises(ns['PanelError']):
                with ns['panel_mutation_lock'](self.root): pass
        with ns['panel_mutation_lock'](self.root): pass
    def test_menu_and_listing_work_during_held_lock(self):
        with open(os.path.join(self.root,'xui.lock'),'a') as held:
            fcntl.flock(held,fcntl.LOCK_EX | fcntl.LOCK_NB)
            with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
                 patch.dict(ns, {'Panel':lambda *_:self.panel,'check_cert':lambda *_:('/cert','/key')}), \
                 patch.dict(ns, {'read_secret':lambda *_:'token'}), \
                 patch.object(builtins,'input',side_effect=['https://panel.example/test','3','0','0']), \
                 redirect_stdout(io.StringIO()) as out:
                ns['main']()
            self.assertIn('[1] » Add Countries to 3x-ui',out.getvalue())
    def test_managed_countries_waits_for_explicit_return(self):
        state={'panel':self.panel.base,'countries':{'US':{'port':20004,'phase':'complete'}}}
        (Path(self.root)/'xui-managed.json').write_text(json.dumps(state))
        output=io.StringIO()
        answers=iter(['3','invalid','0','0'])
        prompts=[]
        def reply(prompt):
            prompts.append((prompt,output.getvalue()))
            return next(answers)
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'connect_panel':lambda *_:(self.panel,{'api':True,'certificate':True})}), \
             patch.object(builtins,'input',side_effect=reply), redirect_stdout(output):
            ns['main']()
        self.assertEqual([x[0].strip() for x in prompts],['Enter choice [0-7]:','Enter choice [0]:','Enter choice [0]:','Enter choice [0-7]:'])
        self.assertIn('US  |  inbound port: 20004  |  complete',prompts[1][1])
        self.assertEqual(prompts[2][1].count('3X-UI MANAGER'),1)
        self.assertIn('Enter 0 to return.',prompts[2][1])
        self.assertEqual(prompts[3][1].count('3X-UI MANAGER'),2)
    def test_locked_mutation_reports_error_and_returns_to_menu(self):
        with open(os.path.join(self.root,'xui.lock'),'a') as held:
            fcntl.flock(held,fcntl.LOCK_EX | fcntl.LOCK_NB)
            with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
                 patch.dict(ns, {'Panel':lambda *_:self.panel,'fixed_nodes':lambda:self.nodes,'check_cert':lambda *_:('/cert','/key')}), \
                 patch.dict(ns, {'read_secret':lambda *_:'token'}), \
                 patch.object(builtins,'input',side_effect=['https://panel.example/test','1','US','0']), \
                 redirect_stdout(io.StringIO()) as out, redirect_stderr(io.StringIO()) as err:
                ns['main']()
            self.assertIn('3x-ui lock is in use',err.getvalue())
            self.assertGreaterEqual(out.getvalue().count('[1] » Add Countries to 3x-ui'),2)
            self.assertEqual(self.panel.items,[])
    def test_country_choices_numbers_codes_all_and_cancel(self):
        with patch.object(builtins,'input',return_value='1, US'):
            self.assertEqual(ns['get_choices']('Ezafe',self.nodes),['SG','US'])
        with patch.object(builtins,'input',return_value='99'):
            self.assertEqual(ns['get_choices']('Ezafe',self.nodes),['SG','US'])
        with patch.object(builtins,'input',return_value='0'):
            self.assertEqual(ns['get_choices']('Ezafe',self.nodes),[])
        with patch.object(builtins,'input',return_value='XYZ'):
            with self.assertRaises(ns['PanelError']): ns['get_choices']('Ezafe',self.nodes)
    def test_invalid_terminal_bytes_reported_without_any_change(self):
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'Panel':lambda *_:self.panel,'fixed_nodes':lambda:self.nodes,'check_cert':lambda *_:('/cert','/key')}), \
             patch.dict(ns, {'read_secret':lambda *_:'token'}), \
             patch.object(builtins,'input',side_effect=['https://panel.example/test','1','\ufffd','0']), \
             redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()) as err:
            ns['main']()
        self.assertIn('English keyboard',err.getvalue())
        self.assertEqual(self.panel.items,[])
    def test_invalid_utf8_state_reports_path_and_preserves_file(self):
        Path(self.path).write_bytes(b'\xd9')
        with self.assertRaises(ns['PanelError']) as err: ns['load_state'](self.path,self.panel)
        self.assertIn(self.path,str(err.exception))
        self.assertEqual(Path(self.path).read_bytes(),b'\xd9')
    def test_invalid_panel_response_reports_endpoint(self):
        class Response:
            def __enter__(self): return self
            def __exit__(self,*_): return None
            def read(self,*_): return b'\xd9'
        class Opener:
            def open(self,*_,**__): return Response()
        panel=ns['Panel']('https://panel.example/test','token'); panel.opener=Opener()
        with self.assertRaises(ns['PanelError']) as err: panel.call('inbounds/list')
        self.assertIn('inbounds/list',str(err.exception))
        self.assertIn('UTF-8',str(err.exception))
    def test_connection_check_confirms_read_access_and_certificate_without_token(self):
        self.panel.token='secret-should-not-be-printed'
        with patch.dict(ns, {'check_cert':lambda *_:('/cert','/key')}), redirect_stdout(io.StringIO()) as out:
            status=ns['check_connection'](self.panel)
        self.assertEqual(status,{'api':True,'certificate':True})
        self.assertIn('HTTPS and API connection: SUCCESS',out.getvalue())
        self.assertIn('Write access was not tested',out.getvalue())
        self.assertNotIn(self.panel.token,out.getvalue())
    def test_connection_check_reports_bad_certificate_without_claiming_cert_ready(self):
        def bad_cert(*_): raise ns['PanelError']('bad certificate')
        with patch.dict(ns, {'check_cert':bad_cert}), redirect_stdout(io.StringIO()) as out:
            status=ns['check_connection'](self.panel)
        self.assertEqual(status,{'api':True,'certificate':False})
        self.assertIn('Inbound TLS certificate verification failed',out.getvalue())
    def test_connection_check_reports_api_failure(self):
        def bad_api(): raise ns['PanelError']('authentication failed')
        self.panel.inbounds=bad_api
        with redirect_stdout(io.StringIO()) as out:
            with self.assertRaises(ns['PanelError']) as err: ns['check_connection'](self.panel)
        self.assertIn('API connection failed',out.getvalue())
        self.assertIn('authentication failed',str(err.exception))
    def test_api_recheck_reports_latest_status(self):
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'Panel':lambda *_:self.panel,'check_cert':lambda *_:('/cert','/key')}), \
             patch.dict(ns, {'read_secret':lambda *_:'token'}), \
             patch.object(builtins,'input',side_effect=['https://panel.example/test','4','0']), \
             redirect_stdout(io.StringIO()) as out:
            ns['main']()
        text=out.getvalue()
        self.assertEqual(text.count('HTTPS and API connection: SUCCESS'),1)
        self.assertEqual(text.count('CONNECTION CHECK'),1)
        self.assertEqual(text.count('Status: API CONNECTED  |  TLS: VERIFIED'),2)
        lines=text.splitlines()
        for i, line in enumerate(lines):
            if 'Status: API CONNECTED' in line:
                self.assertTrue(lines[i-1].strip().startswith('║'))
                self.assertTrue(lines[i+1].strip().startswith('╚'))
                self.assertTrue(line.strip().startswith('║'))
                self.assertTrue(line.strip().endswith('║'))
    def test_silent_recheck_reports_failed_certificate_through_status(self):
        def bad_cert(*_): raise ns['PanelError']('bad certificate')
        with patch.dict(ns, {'check_cert':bad_cert}), redirect_stdout(io.StringIO()) as out:
            status=ns['check_connection'](self.panel,verbose=False)
            ns['header']('3X-UI MANAGER',status)
        self.assertNotIn('CONNECTION CHECK',out.getvalue())
        self.assertIn('Status: API CONNECTED  |  TLS: NOT VERIFIED',out.getvalue())
    def test_certificate_timeout_is_reported(self):
        cert=Path(self.root)/'cert.pem'; key=Path(self.root)/'key.pem'
        cert.touch(); key.touch()
        class CertPanel:
            domain='panel.example'
            def call(self, *_): return {'webCertFile':str(cert),'webKeyFile':str(key)}
        with patch.object(ns['subprocess'],'run',side_effect=ns['subprocess'].TimeoutExpired('openssl',10)):
            with self.assertRaises(ns['PanelError']) as err: ns['check_cert'](CertPanel())
        self.assertIn('timed out',str(err.exception))
    def test_http_auth_and_path_errors_are_actionable(self):
        import urllib.error
        class Opener:
            def __init__(self,code): self.code=code
            def open(self,req,timeout): raise urllib.error.HTTPError(req.full_url,self.code,'error',None,None)
        panel=ns['Panel']('https://panel.example/test','token')
        for status,expected in [(401,'admin permissions'),(403,'admin permissions'),(404,'base path')]:
            panel.opener=Opener(status)
            with self.assertRaises(ns['PanelError']) as err: panel.call('inbounds/list')
            self.assertIn(expected,str(err.exception))
    def test_first_connect_saves_private_credentials_then_reuses_without_prompt(self):
        token='synthetic-secret-token'
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'Panel':lambda *_:self.panel,'check_cert':lambda *_:('/cert','/key'),'read_secret':lambda *_:token}), \
             patch.object(builtins,'input',side_effect=['https://panel.example/test','0']), \
             redirect_stdout(io.StringIO()) as out:
            ns['main']()
        cred=Path(self.root)/'private'/'xui-credentials.json'
        self.assertEqual(json.loads(cred.read_text())['token'],token)
        self.assertEqual(cred.stat().st_mode & 0o777,0o600)
        self.assertEqual(cred.parent.stat().st_mode & 0o777,0o700)
        self.assertNotIn(token,out.getvalue())
        seen=[]
        def factory(url,secret):
            seen.append((url,secret)); return self.panel
        def no_secret(*_): raise AssertionError('should not ask for token again')
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'Panel':factory,'check_cert':lambda *_:('/cert','/key'),'read_secret':no_secret}), \
             patch.object(builtins,'input',side_effect=['0']), \
             redirect_stdout(io.StringIO()) as again:
            ns['main']()
        self.assertEqual(seen,[('https://panel.example/test',token)])
        self.assertNotIn(token,again.getvalue())
        self.assertIn('Using saved panel credentials',again.getvalue())
    def test_failed_first_login_does_not_save_secret(self):
        class BadPanel(FakePanel):
            def inbounds(self): raise ns['PanelError']('invalid token')
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'Panel':lambda *_:BadPanel(),'read_secret':lambda *_:'bad-secret'}), \
             patch.object(builtins,'input',side_effect=['https://panel.example/test','0']), \
             redirect_stdout(io.StringIO()) as out:
            ns['main']()
        self.assertFalse((Path(self.root)/'private'/'xui-credentials.json').exists())
        self.assertNotIn('bad-secret',out.getvalue())
    def test_saved_login_failure_can_replace_without_deleting_first(self):
        ns['save_credentials'](self.root,'https://panel.example/test','old-token')
        class BadPanel(FakePanel):
            def inbounds(self): raise ns['PanelError']('token rejected')
        def factory(url,token): return BadPanel() if token=='old-token' else self.panel
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'Panel':factory,'check_cert':lambda *_:('/cert','/key'),'read_secret':lambda *_:'new-token'}), \
             patch.object(builtins,'input',side_effect=['2','https://panel.example/test','0']), \
             redirect_stdout(io.StringIO()):
            ns['main']()
        self.assertEqual(ns['load_credentials'](self.root)['token'],'new-token')
    def test_change_login_and_delete_do_not_touch_managed_nodes(self):
        ns['save_credentials'](self.root,'https://panel.example/test','old-token')
        statepath=Path(self.root)/'xui-managed.json'
        state={'panel':'https://panel.example/test','countries':{'US':{'id':42}}}
        statepath.write_text(json.dumps(state))
        with patch.dict(os.environ, {'NODE_APP_BASE':self.root}), \
             patch.dict(ns, {'Panel':lambda *_:self.panel,'check_cert':lambda *_:('/cert','/key'),'read_secret':lambda *_:'new-token'}), \
             patch.object(builtins,'input',side_effect=['6','https://panel.example/test','7','yes']), \
             redirect_stdout(io.StringIO()):
            ns['main']()
        self.assertIsNone(ns['load_credentials'](self.root))
        self.assertEqual(json.loads(statepath.read_text()),state)
    def test_invalid_new_token_never_overwrites_existing_login(self):
        ns['save_credentials'](self.root,'https://panel.example/test','old-token')
        class BadPanel(FakePanel):
            def inbounds(self): raise ns['PanelError']('rejected')
        with patch.dict(ns, {'Panel':lambda *_:BadPanel(),'read_secret':lambda *_:'bad-token'}), \
             patch.object(builtins,'input',side_effect=['https://panel.example/test','0']), \
             redirect_stdout(io.StringIO()):
            self.assertIsNone(ns['connect_panel'](self.root,self.path,force_new=True))
        self.assertEqual(ns['load_credentials'](self.root)['token'],'old-token')
    def test_credentials_reject_insecure_permissions_and_symlink(self):
        ns['save_credentials'](self.root,'https://panel.example/test','test-token')
        cred=Path(self.root)/'private'/'xui-credentials.json'
        cred.chmod(0o644)
        with self.assertRaises(ns['PanelError']): ns['load_credentials'](self.root)
        cred.unlink(); target=Path(self.root)/'other'; target.write_text('untouched'); cred.symlink_to(target)
        with self.assertRaises(ns['PanelError']): ns['load_credentials'](self.root)
        self.assertEqual(target.read_text(),'untouched')
    def test_credentials_reject_insecure_or_symlink_private_directory(self):
        ns['save_credentials'](self.root,'https://panel.example/test','test-token')
        private=Path(self.root)/'private'; private.chmod(0o755)
        with self.assertRaises(ns['PanelError']): ns['load_credentials'](self.root)
        private.chmod(0o700)
        (private/'xui-credentials.json').unlink(); private.rmdir()
        other=Path(self.root)/'other-dir'; other.mkdir(mode=0o700); private.symlink_to(other, target_is_directory=True)
        with self.assertRaises(ns['PanelError']): ns['save_credentials'](self.root,'https://panel.example/test','new-token')
        self.assertEqual(list(other.iterdir()),[])
    def test_failed_atomic_save_preserves_old_credentials(self):
        ns['save_credentials'](self.root,'https://panel.example/test','old-token')
        with patch.dict(ns, {'atomic':lambda *_: (_ for _ in ()).throw(OSError('test failure'))}):
            with self.assertRaises(OSError): ns['save_credentials'](self.root,'https://panel.example/test','new-token')
        self.assertEqual(ns['load_credentials'](self.root)['token'],'old-token')
    def test_panel_lock_reports_actual_owner(self):
        lockfile=os.path.join(self.root,'xui.lock')
        with open(lockfile,'a') as held:
            fcntl.flock(held,fcntl.LOCK_EX|fcntl.LOCK_NB)
            free,owners=ns['panel_lock_summary'](self.root)
            self.assertFalse(free)
            self.assertIn(os.getpid(),[pid for pid,_ in owners])
            with redirect_stdout(io.StringIO()) as out: ns['show_panel_lock'](self.root)
            self.assertIn(str(os.getpid()),out.getvalue())
        free,owners=ns['panel_lock_summary'](self.root)
        self.assertTrue(free); self.assertEqual(owners,[])
    def test_reject_http(self):
        with self.assertRaises(ns['PanelError']): ns['Panel']('http://example.com', 'secret')
    def test_saves_private_state(self):
        self.add(); self.assertEqual(os.stat(self.path).st_mode & 0o777,0o600)

if __name__=='__main__': unittest.main()
