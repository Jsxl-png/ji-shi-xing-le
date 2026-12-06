#!/usr/bin/env python3
"""Offline publication regressions; all gh/network calls are mocked."""
import hashlib, json, pathlib, subprocess, tempfile, unittest
from unittest.mock import patch
from prepare_publication import ASSETS, REPOSITORY, prepare
import publish_release as publisher

TAG='peng-motionwallpaper-build-42'; SHA='a'*40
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
        for tag,sha in (('peng-switch-build-42',SHA),(TAG,'main'),('peng-motionwallpaper-build-0',SHA)):
            with self.assertRaises(ValueError): prepare(self.root,tag,sha)
    def test_wrong_repository_cannot_call_gh(self):
        with patch.object(publisher,'gh') as mocked, self.assertRaises(ValueError): publisher.publish(self.root,TAG,SHA,'other/repo',self.manifest)
        mocked.assert_not_called()
    def simulate(self,bad_tag=False,bad_download=False,bad_assets=False):
        calls=[]; published=False
        def fake_gh(*args):
            nonlocal published
            calls.append(args)
            if args[:2]==('release','download'):
                target=pathlib.Path(args[args.index('--dir')+1])
                for name in ASSETS: (target/name).write_bytes((self.root/name).read_bytes())
                if bad_download: (target/ASSETS[0]).write_bytes(b'tampered')
            if args[:2]==('release','edit'): published=True
            return '{}'
        def fake_api(path):
            if '/git/ref/' in path: return {'object':{'type':'commit','sha':'b'*40 if bad_tag else SHA}}
            assets=[{'name':n,'state':'uploaded','size':(self.root/n).stat().st_size} for n in ASSETS]
            if bad_assets: assets=assets[:-1]
            return {'draft':not published,'prerelease':True,'assets':assets,'html_url':'https://example.invalid/mock'}
        with patch.object(publisher,'gh',side_effect=fake_gh),patch.object(publisher,'api',side_effect=fake_api):
            if bad_tag or bad_download or bad_assets:
                with self.assertRaises(ValueError): publisher.publish(self.root,TAG,SHA,REPOSITORY,self.manifest)
                self.assertFalse(published)
            else:
                publisher.publish(self.root,TAG,SHA,REPOSITORY,self.manifest); self.assertTrue(published)
                create=next(x for x in calls if x[:2]==('release','create'))
                self.assertIn('--draft',create); self.assertIn('--verify-tag',create); self.assertEqual(create[create.index('--target')+1],SHA)
                self.assertEqual({pathlib.Path(x).name for x in create[3:7]},set(ASSETS))
        return calls
    def test_success_draft_upload_verify_then_publish(self): self.simulate()
    def test_wrong_existing_tag_never_publishes(self): self.simulate(bad_tag=True)
    def test_corrupt_uploaded_asset_never_publishes(self): self.simulate(bad_download=True)
    def test_missing_uploaded_asset_never_publishes(self): self.simulate(bad_assets=True)
    def test_existing_tag_creation_failure_never_creates_release(self):
        with patch.object(publisher,'gh',side_effect=subprocess.CalledProcessError(1,['gh'])) as mocked, self.assertRaises(subprocess.CalledProcessError): publisher.publish(self.root,TAG,SHA,REPOSITORY,self.manifest)
        self.assertEqual(mocked.call_count,1)
if __name__=='__main__': unittest.main()
