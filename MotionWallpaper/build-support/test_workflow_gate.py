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
 def test_fixed_candidate_tag_not_run_number(self):
  self.assertIn('RELEASE_TAG: peng-motionwallpaper-build-6',self.wf)
  self.assertNotIn('github.run_number',self.wf)
 def test_all_required_suites_explicit_in_both_modes(self):
  b=self.wf.split('\n  build:\n',1)[1].split('\n  validate-dual:\n',1)[0]
  p=self.wf.split('\n  publication-tests:\n',1)[1].split('\n  build:\n',1)[0]
  for mode in ('','-O '):
   self.assertIn('python3 '+mode+'-m unittest -v test_publication.py test_workflow_gate.py',p)
   for suite in ('prefs/test_prefs.py prefs/test_persistence.py','test_verify.py','test_home_runtime.py prefs/test_home_diagnostics.py'):
    command='python3 '+mode+'-m unittest -v '+suite
    self.assertIn(command,b);self.assertLess(b.index(command),b.index('gmake package'))
  self.assertNotIn('unittest discover',self.wf)
  self.assertNotIn('continue-on-error',self.wf)
  self.assertIn('needs: publication-tests',b)
 def test_native_matrix_target_and_strict_final_gates(self):
  self.assertIn('scheme: [rootless, roothide]',self.wf)
  self.assertIn('TARGET=iphone:clang:16.5:15.0 ARCHS="arm64 arm64e"',self.wf)
  self.assertEqual(self.wf.count('python3 MotionWallpaper/build-support/assemble_release.py'),2)
  self.assertEqual(self.wf.count('--expected-tag "$RELEASE_TAG"'),3)
  self.assertIn('publish_release.py --directory release --tag "$RELEASE_TAG" --commit "$GITHUB_SHA"',self.release)
if __name__=='__main__': unittest.main()
