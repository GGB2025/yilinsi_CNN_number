"""Accept only Efinity run-status/serialization changes after PGM, then reseal.

No hardware input or project setting may change during the native build.
"""
from pathlib import Path
import hashlib,json,subprocess,sys,xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[1];folder=ROOT/sys.argv[1]
sys.path.insert(0,str(ROOT/'tools'))
from nn_verify_project import dependencies
BOOKKEEPING={'last_change','last_run_state','last_run_flow','config_result_in_sync','design_ood','place_ood','route_ood'}
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
def signature(node,is_root=False):
 return (node.tag,sorted((k,v) for k,v in node.attrib.items() if not (is_root and k in BOOKKEEPING)),(node.text or '').strip(),tuple(signature(c) for c in node))
used=folder/'project_used.xml';old=ET.parse(used).getroot();current=ET.parse(ROOT/'ti60f225_oob.xml').getroot()
assert signature(old,True)==signature(current,True),'Project graph/device/clock/build settings changed during tools'
manifest=json.loads((folder/'nn_manifest_used.json').read_text(encoding='utf-8'))
inputs=manifest['implementation_inputs'];assert dependencies()==set(inputs),'Active source graph changed'
assert sha(used)==inputs['ti60f225_oob.xml'],'Original build XML hash does not match preflight'
for name,digest in inputs.items():
 if name!='ti60f225_oob.xml':assert sha(ROOT/name)==digest,('Input changed during build',name)
result=dict(project_semantics_unchanged=True,all_other_inputs_unchanged=True,
 project_used_sha256=sha(used),project_after_pgm_sha256=sha(ROOT/'ti60f225_oob.xml'),
 root_bookkeeping_changes={k:dict(before=old.get(k),after=current.get(k)) for k in BOOKKEEPING if old.get(k)!=current.get(k)})
(folder/'project_after_pgm.xml').write_bytes((ROOT/'ti60f225_oob.xml').read_bytes())
# Fresh XML bindings; no inference rerun is needed because all HDL/ROM/Golden
# and test-fixture hashes above are unchanged, and XML semantics are identical.
for script,args,log in [('nn_static_check.py',[],'post_build_static.log'),('nn_slang_check.py',[],None),('nn_verify_project.py',['--seal'],'post_build_seal.log'),('nn_verify_project.py',[],'post_build_verify.log')]:
 path=ROOT/'analysis/nn_v2_rtl/slang.log' if log is None else folder/log
 with path.open('w',encoding='utf-8') as f:subprocess.run([sys.executable,str(ROOT/'tools'/script)]+args,cwd=ROOT,stdout=f,stderr=subprocess.STDOUT,check=True)
(folder/'nn_manifest_after_pgm.json').write_bytes((ROOT/'doc/NN_V2_MANIFEST.json').read_bytes())
(folder/'nn_post_build_verification.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print('PASS post-build XML metadata and all protected hardware inputs',json.dumps(result))
