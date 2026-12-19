"""Require the actual post-route design to fit Ti60 and the 16-DSP cap."""
from pathlib import Path
import json,re,sys
folder=Path(sys.argv[1]);text=(folder/'ti60f225_oob.route.rpt').read_text(encoding='utf-8',errors='replace')
result={}
for key in ['XLRs','Memory Blocks','DSP Blocks']:
 m=re.search(r'^'+re.escape(key)+r':\s*(\d+)\s*/\s*(\d+)',text,re.M);assert m,key;result[key]=dict(used=int(m[1]),capacity=int(m[2]))
result['passed']=all(v['used']<=v['capacity'] for v in result.values()) and result['DSP Blocks']['used']<=16
(folder/'nn_resource_acceptance.json').write_text(json.dumps(result,indent=2),encoding='utf-8');print(json.dumps(result,indent=2))
raise SystemExit(0 if result['passed'] else 2)
