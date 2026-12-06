"""Offline checks of the exact reviewed release condition, not a live CI proof."""
import pathlib,unittest
ROOT=pathlib.Path(__file__).resolve().parents[2]
WF=ROOT/'.github/workflows/motion-wallpaper.yml'
CONDITION="((github.event_name == 'workflow_dispatch' && inputs.publish) || (github.event_name == 'push' && github.ref == 'refs/heads/main' && github.event.head_commit.id == github.sha && contains(github.event.head_commit.message, '[motionwallpaper-reviewed-release]'))) && github.repository == 'Jsxl-png/ji-shi-xing-le' && needs.build.result == 'success' && needs.validate-dual.result == 'success'"
def allowed(event='push',manual=False,branch='refs/heads/main',same_sha=True,marker=False,repo=True,build=True,dual=True):
 return repo and build and dual and ((event=='workflow_dispatch' and manual) or (event=='push' and branch=='refs/heads/main' and same_sha and marker))
class GateTests(unittest.TestCase):
 def setUp(self): self.wf=WF.read_text();self.release=self.wf.split('\n  release:\n',1)[1]
 def test_exact_review_gate_expression(self): self.assertIn('if: ${{ '+CONDITION+' }}',self.release)
 def test_ordinary_push_not_authorized(self):
  self.assertFalse(allowed()); self.assertFalse(allowed(event='workflow_dispatch'));self.assertFalse(allowed(event='pull_request',marker=True,manual=True))
 def test_reviewed_push_bound_to_commit_branch_repo_and_both_builds(self):
  self.assertTrue(allowed(marker=True))
  for key,value in [('same_sha',False),('branch','refs/heads/other'),('repo',False),('build',False),('dual',False)]: self.assertFalse(allowed(marker=True,**{key:value}),key)
 def test_manual_default_off_and_exact_event(self):
  self.assertIn('default: false',self.wf);self.assertTrue(allowed(event='workflow_dispatch',manual=True));self.assertFalse(allowed(event='push',manual=True))
 def test_read_only_builds_only_release_can_write(self):
  self.assertEqual(self.wf.count('contents: write'),1);self.assertIn('contents: write',self.release);self.assertIn('needs: [build, validate-dual]',self.release);self.assertIn('branches: [main]',self.wf)
 def test_generate_icons_before_native_tests_and_compile(self):
  b=self.wf.split('\n  build:\n',1)[1].split('\n  validate-dual:\n',1)[0]
  gen=b.index('python3 build-support/prepare_icons.py');self.assertLess(gen,b.index('python3 -m unittest -v test_verify.py'));self.assertLess(gen,b.index('gmake package'))
if __name__=='__main__': unittest.main()
