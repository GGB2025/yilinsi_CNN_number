"""Extract actual mapping, physical resources and all STA clock pairs."""
from pathlib import Path
import hashlib,json,re,sys
folder=Path(sys.argv[1]);stem='ti60f225_oob'
def read(s):return (folder/s).read_text(encoding='utf-8',errors='replace')
result=dict(build_directory=str(folder),report_hashes={})
for suffix in ['map.rpt','place.rpt','route.rpt','timing.rpt']:
 p=folder/(stem+'.'+suffix)
 if p.exists():result['report_hashes'][suffix]=hashlib.sha256(p.read_bytes()).hexdigest()
m=read(stem+'.map.rpt').split('### ### Resource Summary (begin) ### ### ###')[-1]
result['synthesis_cells']={k:int(v) for k,v in re.findall(r'^(EFX_\w+)\s*:\s*(\d+)\s*$',m,re.M)}
route=folder/(stem+'.route.rpt')
if route.exists():
 text=read(route.name)
 result['physical_resources']={k:dict(used=int(a),capacity=int(b)) for k,a,b in re.findall(r'^(XLRs|Memory Blocks|DSP Blocks):\s*(\d+)\s*/\s*(\d+)',text,re.M)}
 result['physical_xlr_categories']={k:int(n) for k,n in re.findall(r'^\s*XLRs needed for (.*?):\s*(\d+)\s*/',text,re.M)}
 result['physical_xlr_ffs']=sum(n for k,n in result['physical_xlr_categories'].items() if k=='FF' or k.endswith('+ FF') or k.endswith('+FF'))
 result['physical_logic_lut_xlrs']=sum(n for k,n in result['physical_xlr_categories'].items() if k in ['Logic','Logic + FF'])
timing=folder/(stem+'.timing.rpt')
if timing.exists():
 text=read(timing.name)
 for kind,begin,end in [('setup','Setup (Max) Clock Relationship','Hold (Min) Clock Relationship'),('hold','Hold (Min) Clock Relationship','NOTE:')]:
  section=text.split(begin,1)[1].split(end,1)[0]
  result[kind+'_clock_pairs']=[dict(launch=a,capture=b,constraint_ns=float(c),slack_ns=float(d)) for a,b,c,d in re.findall(r'^\s*(\w+)\s+(\w+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+\(',section,re.M)]
 for kind,begin,end in [('setup','3. Path Details for Max Critical Paths (begin)','4. Path Details for Min Critical Paths (begin)'),('hold','4. Path Details for Min Critical Paths (begin)',None)]:
  section=text.split(begin,1)[1]
  if end:section=section.split(end,1)[0]
  paths=[]
  for chunk in re.split(r'\+\+\+\+ Path \d+ \++',section)[1:]:
   values={k:v.strip() for k,v in re.findall(r'^(Path Begin|Path End|Launch Clock|Capture Clock|Slack|Logic Level)\s*:\s*([^\r\n]+)',chunk,re.M)}
   if 'Slack' in values:
    values['slack_ns']=float(values['Slack'].split()[0]);paths.append(values)
  result[kind+'_top5_violations']=sorted([p for p in paths if p['slack_ns']<0],key=lambda p:p['slack_ns'])[:5]
  result[kind+'_hdmi_top5_violations']=sorted([p for p in paths if p['slack_ns']<0 and p.get('Launch Clock','').startswith('hdmi_tx_slow_clk') and p.get('Capture Clock','').startswith('hdmi_tx_slow_clk')],key=lambda p:p['slack_ns'])[:5]
 result['all_timing_passed']=all(p['slack_ns']>=0 for kind in ['setup','hold'] for p in result[kind+'_clock_pairs'])
(folder/'nn_implementation_summary.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps(result,indent=2))
