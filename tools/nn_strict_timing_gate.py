"""Final release STA gate: every reported setup/hold pair >=0, no exceptions."""
from pathlib import Path
import hashlib,json,re,sys
folder=Path(sys.argv[1]);report=folder/'ti60f225_oob.timing.rpt'
text=report.read_text(encoding='utf-8',errors='replace')
def rows(begin,end):
 section=text.split(begin,1)[1].split(end,1)[0]
 return [dict(launch=a,capture=b,constraint_ns=float(c),slack_ns=float(d))
  for a,b,c,d in re.findall(r'^\s*(\S+)\s+(\S+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+\(',section,re.M)]
setup=rows('Setup (Max) Clock Relationship','Hold (Min) Clock Relationship')
hold=rows('Hold (Min) Clock Relationship','NOTE:')
assert setup and hold,'Missing actual STA clock relationships'
hdmi=[r for r in setup if r['launch']==r['capture']=='hdmi_tx_slow_clk']
assert hdmi and abs(hdmi[0]['constraint_ns']-7.1429)<.001,'140MHz constraint absent/changed'
negative_setup=[r for r in setup if r['slack_ns']<0];negative_hold=[r for r in hold if r['slack_ns']<0]
result=dict(accepted=not negative_setup and not negative_hold,no_exceptions=True,
 setup_min_ns=min(r['slack_ns'] for r in setup),hold_min_ns=min(r['slack_ns'] for r in hold),
 negative_setup=negative_setup,negative_hold=negative_hold,setup_clock_pairs=setup,hold_clock_pairs=hold,
 timing_report_sha256=hashlib.sha256(report.read_bytes()).hexdigest())
(folder/'timing_acceptance.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps(result,indent=2));raise SystemExit(0 if result['accepted'] else 2)
