#!/usr/bin/env python3
"""Offline publication regressions; all gh/network calls are mocked."""
import copy, hashlib, io, json, pathlib, subprocess, tempfile, unittest
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit
from prepare_publication import ASSETS, REPOSITORY, prepare
import publish_release as publisher

TAG='peng-motionwallpaper-build-6'; SHA='a'*40
class FakeGitHub:
    """Stateful HTTP/gh boundary: by-tag GET cannot see a draft. No real gh runs."""
    def __init__(self,root):
        self.root=root; self.calls=[]; self.reads=0; self.patches=0
        self.tag_exists=False; self.tag_sha=SHA; self.data={}
        self.fail=None; self.created_override={}; self.on_read=lambda info,count: None
        self.info={'id':987,'tag_name':TAG,'target_commitish':SHA,'draft':True,
                   'prerelease':True,'assets':[],'html_url':'https://example.invalid/mock',
                   'upload_url':f'https://uploads.github.com/repos/{REPOSITORY}/releases/987/assets{{?name,label}}'}
    def error(self): raise subprocess.CalledProcessError(1,['gh','api'],stderr='HTTP 404 or conflict (mock)')
    def __call__(self,command,text=True):
        args=command[1:]; self.calls.append((tuple(args),text))
        assert command[0]=='gh' and args[0]=='api',args
        assert '--clobber' not in args and 'DELETE' not in args,args
        path=next(a for a in args if a.startswith(('repos/','https://')))
        method=args[args.index('--method')+1] if '--method' in args else 'GET'
        fields={args[i+1].split('=',1)[0]:args[i+1].split('=',1)[1]
                for i,a in enumerate(args) if a in ('-f','-F')}
        base=f'repos/{REPOSITORY}'
        if path==base+'/git/refs':
            assert method=='POST' and fields=={'ref':'refs/tags/'+TAG,'sha':SHA}
            if self.tag_exists: self.error()
            self.tag_exists=True; result={}
        elif path==base+'/git/ref/tags/'+TAG:
            assert method=='GET'
            result={'object':{'type':'commit','sha':self.tag_sha}}
        elif path==base+'/releases':
            assert method=='POST' and fields['tag_name']==TAG and fields['target_commitish']==SHA
            assert fields['draft']=='true' and fields['prerelease']=='true' and fields['make_latest']=='false'
            assert fields['body']==publisher.NOTES
            if self.fail=='create': self.error()
            result=copy.deepcopy(self.info); result.update(self.created_override)
        elif path==base+'/releases/tags/'+TAG:
            if self.info['draft']: self.error()
            result=self.info
        elif path==base+'/releases/987':
            if method=='GET':
                self.reads+=1; result=copy.deepcopy(self.info); self.on_read(result,self.reads)
            else:
                assert method=='PATCH' and fields=={'draft':'false','prerelease':'true'}
                self.patches+=1; self.info['draft']=False; result=self.info
                if self.fail=='patch_response': self.error()
        elif path.startswith('https://uploads.github.com/'):
            assert path.split('?')[0]==self.info['upload_url'].split('{')[0] and method=='POST'
            assert 'Content-Type: application/octet-stream' in args
            name=parse_qs(urlsplit(path).query)['name'][0]
            if self.fail=='upload2' and len(self.data)==1: self.error()
            assert name not in {a['name'] for a in self.info['assets']}
            source=pathlib.Path(args[args.index('--input')+1]); assert source==self.root/name
            data=source.read_bytes(); aid=101+len(self.data); self.data[aid]=data
            result={'id':aid,'name':name,'size':len(data),'state':'uploaded'}
            self.info['assets'].append(result)
            if self.fail=='local_change': (self.root/ASSETS[0]).write_bytes(b'changed')
        elif path.startswith(base+'/releases/assets/'):
            assert method=='GET' and text is False and 'Accept: application/octet-stream' in args
            data=self.data[int(path.rsplit('/',1)[-1])]
            return b'X'+data[1:] if self.fail=='corrupt_download' else data
        else: raise AssertionError('unexpected endpoint: '+path)
        assert text is True
        return json.dumps(result)

class PublicationTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        self.root=pathlib.Path(self.tmp.name)/'release'; self.root.mkdir()
        for name in ASSETS[:-1]: (self.root/name).write_bytes(('synthetic transport fixture '+name).encode())
        (self.root/'SHA256SUMS').write_text(''.join(hashlib.sha256((self.root/n).read_bytes()).hexdigest()+'  '+n+'\n' for n in ASSETS[:-1]))
        self.manifest=pathlib.Path(self.tmp.name)/'manifest.json'; self.manifest.write_text(json.dumps(prepare(self.root,TAG,SHA)))
    def test_exact_four_assets(self): self.assertEqual(set(prepare(self.root,TAG,SHA)['assets']),set(ASSETS))
    def test_missing_scheme(self):
        (self.root/ASSETS[1]).unlink()
        with self.assertRaises(ValueError): prepare(self.root,TAG,SHA)
    def test_extra_asset(self):
        (self.root/'private.mp4').write_bytes(b'private')
        with self.assertRaises(ValueError): prepare(self.root,TAG,SHA)
    def test_hash_changed(self):
        (self.root/ASSETS[0]).write_bytes(b'changed')
        with self.assertRaises(ValueError): prepare(self.root,TAG,SHA)
    def test_link_rejected(self):
        p=self.root/ASSETS[0]; data=p.read_bytes(); p.unlink(); target=pathlib.Path(self.tmp.name)/'link-target'; target.write_bytes(data); p.symlink_to(target)
        with self.assertRaises(ValueError): prepare(self.root,TAG,SHA)
    def test_wrong_tag_or_commit(self):
        for tag,sha in (('peng-switch-build-42',SHA),(TAG,'main'),('peng-motionwallpaper-build-0',SHA),
                        ('peng-motionwallpaper-build-1',SHA),('peng-motionwallpaper-build-2',SHA),
                        ('peng-motionwallpaper-build-3',SHA),('peng-motionwallpaper-build-4',SHA),
                        ('peng-motionwallpaper-build-5',SHA),
                        (TAG,'9986a3449d09c0ac2a777a786c2886a2ca6ab806'),
                        (TAG,'19b4193d2191346fc389a87b447323c178e629fa'),
                        (TAG,'9886ed8ce9aeda48b05593f7f6d2468514408d4b'),
                        (TAG,'93594c8f80e5e75bd3f717cd1d1aad24a6ff0004'),
                        (TAG,'af0e3c211b38bd008dbda8e04512966d6047ddc2')):
            with self.assertRaises(ValueError): prepare(self.root,tag,sha)
    def test_wrong_repository_cannot_call_gh(self):
        with patch.object(publisher,'gh') as mocked, self.assertRaises(ValueError): publisher.publish(self.root,TAG,SHA,'other/repo',self.manifest)
        mocked.assert_not_called()
    def run_publisher(self,server):
        output=io.StringIO()
        with patch.object(publisher.subprocess,'check_output',side_effect=server),patch('sys.stdout',output):
            publisher.publish(self.root,TAG,SHA,REPOSITORY,self.manifest)
        return json.loads(output.getvalue())
    def blocked(self,server,exception=ValueError):
        with self.assertRaises(exception): self.run_publisher(server)
        self.assertEqual(server.patches,0)
        self.assertTrue(server.info['draft'])
    def test_success_uses_returned_release_and_asset_ids_without_tag_lookup(self):
        server=FakeGitHub(self.root); result=self.run_publisher(server)
        self.assertTrue(result['published']); self.assertEqual(result['release_id'],987)
        self.assertEqual(server.patches,1); self.assertFalse(server.info['draft'])
        self.assertEqual(len(server.data),4)
        self.assertFalse(any('/releases/tags/' in str(args) for args,text in server.calls))
        downloads=[args for args,text in server.calls if not text]
        self.assertEqual(len(downloads),4)
        self.assertEqual({args[1].rsplit('/',1)[-1] for args in downloads},{'101','102','103','104'})
        self.assertEqual(server.reads,7)  # draft before each upload + before/after verification + public
    def test_api_by_tag_404_for_draft_but_by_id_succeeds(self):
        server=FakeGitHub(self.root)
        with self.assertRaises(subprocess.CalledProcessError):
            server(['gh','api',f'repos/{REPOSITORY}/releases/tags/{TAG}'])
        self.assertTrue(json.loads(server(['gh','api',f'repos/{REPOSITORY}/releases/987']))['draft'])
    def test_existing_tag_creation_failure_never_creates_release(self):
        server=FakeGitHub(self.root); server.tag_exists=True
        self.blocked(server,subprocess.CalledProcessError); self.assertEqual(len(server.calls),1)
    def test_wrong_tag_commit_never_creates_release(self):
        server=FakeGitHub(self.root); server.tag_sha='b'*40
        self.blocked(server); self.assertEqual(len(server.calls),2)
    def test_changed_manifest_cannot_call_gh(self):
        self.manifest.write_text('{}')
        server=FakeGitHub(self.root); self.blocked(server); self.assertFalse(server.calls)
    def test_create_failure_is_not_retried(self):
        server=FakeGitHub(self.root); server.fail='create'
        self.blocked(server,subprocess.CalledProcessError); self.assertEqual(len(server.calls),3)
    def test_invalid_create_identity_or_non_draft_never_uploads(self):
        for override in ({'id':None},{'id':True},{'id':0},{'tag_name':'other'},
                         {'target_commitish':'main'},{'draft':False},{'prerelease':False},
                         {'upload_url':'https://attacker.invalid/assets'}):
            with self.subTest(override=override):
                server=FakeGitHub(self.root); server.created_override=override
                self.blocked(server); self.assertFalse(server.data)
    def test_public_or_wrong_identity_is_rejected_at_each_draft_read(self):
        for count in range(1,7):
            for field,value in (('draft',False),('id',999),('tag_name','other'),
                                ('target_commitish','main'),('prerelease',False)):
                with self.subTest(count=count,field=field):
                    server=FakeGitHub(self.root)
                    server.on_read=lambda info,n: info.update({field:value}) if n==count else None
                    self.blocked(server)
    def test_missing_extra_duplicate_wrong_size_or_incomplete_asset_blocks_publish(self):
        mutations=[lambda a:a.pop(),lambda a:a.append(dict(a[0],name='unexpected')),
                   lambda a:a.append(a[0]),lambda a:a[0].update(size=999),
                   lambda a:a[0].update(state='starter'),lambda a:a[0].update(id=0),
                   lambda a:a[0].update(id=a[1]['id'])]
        for mutate in mutations:
            with self.subTest(mutate=mutate):
                server=FakeGitHub(self.root)
                server.on_read=lambda info,n: mutate(info['assets']) if n==5 else None
                self.blocked(server)
    def test_asset_replacement_after_download_blocks_publish(self):
        server=FakeGitHub(self.root)
        server.on_read=lambda info,n: info['assets'][0].update(id=999) if n==6 else None
        self.blocked(server)
    def test_tag_moved_during_verification_blocks_publish(self):
        server=FakeGitHub(self.root)
        def move(info,n):
            if n==6: server.tag_sha='b'*40
        server.on_read=move; self.blocked(server)
    def test_corrupt_download_or_local_change_blocks_publish(self):
        for fail in ('corrupt_download','local_change'):
            with self.subTest(fail=fail):
                server=FakeGitHub(self.root); server.fail=fail; self.blocked(server)
    def test_upload_failure_leaves_draft_without_retry_or_clobber(self):
        server=FakeGitHub(self.root); server.fail='upload2'
        self.blocked(server,subprocess.CalledProcessError)
        uploads=[args for args,text in server.calls if any(a.startswith('https://uploads.github.com/') for a in args)]
        self.assertEqual(len(uploads),2); self.assertEqual(len(server.data),1)
    def test_failed_patch_response_is_ambiguous_and_never_retried(self):
        server=FakeGitHub(self.root); server.fail='patch_response'
        with self.assertRaises(subprocess.CalledProcessError): self.run_publisher(server)
        self.assertEqual(server.patches,1); self.assertFalse(server.info['draft'])
    def test_final_public_status_is_verified(self):
        server=FakeGitHub(self.root)
        server.on_read=lambda info,n: info.update(prerelease=False) if n==7 else None
        with self.assertRaises(ValueError): self.run_publisher(server)
        self.assertEqual(server.patches,1)
if __name__=='__main__': unittest.main()
