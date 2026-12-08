#!/usr/bin/env python3
"""Closed-world input/delta negatives and nonmutation proof; pure Python only."""
from pathlib import Path
import copy,hashlib,json,shutil,sys,tempfile
E=Path(__file__).resolve().parent; C=E.parent/'gate-candidate';sys.path.insert(0,str(C))
import verify_features026 as v
results=[]
def reject(label,call):
 try:call()
 except (AssertionError,FileNotFoundError,ValueError) as exc:
  item={'name':label,'status':'REJECTED','reason':str(exc)};results.append(item);print(json.dumps(item),flush=True)
 else:raise AssertionError('closed-world survivor '+label)
def manifest(root):return {p.relative_to(root).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in root.rglob('*') if p.is_file()}
before=manifest(C)
with tempfile.TemporaryDirectory(prefix='ps026-inputs-') as temp:
 root=Path(temp)/'input';shutil.copytree(C,root)
 (root/'Unexpected.mm').write_text('// unauthorized new runtime source\n')
 reject('extra-runtime-file',lambda:v.verify_actual(root));(root/'Unexpected.mm').unlink()
 path=root/'PSRingMorphTheme.h';raw=path.read_bytes();path.unlink()
 reject('deleted-introduced-header',lambda:v.verify_actual(root))
 path.symlink_to(C/'PSRingMorphTheme.h');reject('symlink-runtime-header',lambda:v.verify_actual(root));path.unlink();path.write_bytes(raw)
 dest=Path(temp)/'existing';dest.mkdir();(dest/'MUST_REMAIN').write_text('sentinel')
 reject('existing-projection-destination',lambda:v.reconstruct_legacy(root,dest));assert (dest/'MUST_REMAIN').read_text()=='sentinel'
 reject('projection-inside-input',lambda:v.reconstruct_legacy(root,root/'new-copy'))
 data=v._data();raw=(root/'PSRenderer.h').read_bytes();entry=data['files']['PSRenderer.h']
 for label,change in [
 ('missing-approved-inverse-hunk',lambda e:e['hunks'].pop()),
 ('duplicate-approved-inverse-hunk',lambda e:e['hunks'].insert(0,copy.deepcopy(e['hunks'][0]))),
 ('unknown-approved-inverse-context',lambda e:e['hunks'][0].update(current='UNKNOWN CONTEXT')),
 ('wrong-exact-hunk-offset',lambda e:e['hunks'][0].update(offset=e['hunks'][0]['offset']+1)),
 ('wrong-recovered-sha',lambda e:e.update(legacy_sha256='0'*64))]:
  bad=copy.deepcopy(entry);change(bad);reject(label,lambda:v._inverse('PSRenderer.h',raw,bad))
 # Actual gate succeeds afterward; fixture operations did not corrupt inputs.
 v.verify(root)
assert manifest(C)==before,'input candidate modified during validation'
result={'status':'PASS','input_nonmutation':True,'negative_count':len(results),'negative_results':results,'scope':'source/delta/projection APIs only; no native/package claims'}
(E/'closedworld-results.json').write_text(json.dumps(result,indent=2)+'\n')
print('PASS_CLOSEDWORLD',len(results),'negatives; input unchanged')
