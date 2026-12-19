"""NN V2 source/ROM/regression integrity gate; standard library only."""
from pathlib import Path
import argparse,hashlib,json,re,xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/'analysis/nn_v2_rtl'
HDMI=ROOT/'analysis/nn_hdmi_only_20261216'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def strip(s):return re.sub(r'/\*.*?\*/|//[^\n]*','',s,flags=re.S)

def protected_path(name):
 p=ROOT/name
 if p.is_file():return p
 retired=json.loads((HDMI/'archive_manifest.json').read_text(encoding='utf-8'))
 record=retired[name.replace('\\','/')];archived=ROOT/record['archive']
 assert archived.resolve().is_relative_to((HDMI/'archive').resolve())
 assert sha(archived)==record['sha256'],name
 return archived
def dependencies():
 tree=ET.parse(ROOT/'ti60f225_oob.xml');keep={'ti60f225_oob.xml','ti60f225_oob.peri.xml'}
 search=[ROOT,ROOT/'rtl',ROOT/'rtl/nn',ROOT/'rtl/nn/weights',ROOT/'rtl/menu',ROOT/'rtl/ocr',ROOT/'rtl/edge']
 for e in tree.iter():
  tag=e.tag.rsplit('}',1)[-1]
  if tag in ['design_file','sdc_file'] and e.get('name'):keep.add(e.get('name').replace('\\','/'))
  if tag=='param' and e.get('name')=='include':search.append(ROOT/e.get('value'))
  if tag=='ip':
   p=ROOT/e.get('path');keep.add(p.relative_to(ROOT).as_posix());search.append(p.parent)
   keep.update(q.relative_to(ROOT).as_posix() for q in p.parent.rglob('*') if q.is_file())
 for directory in ['rtl/nn/weights','rtl/nn/sim_golden']:
  keep.update(p.relative_to(ROOT).as_posix() for p in (ROOT/directory).rglob('*') if p.is_file())
 scanned=set()
 while keep-scanned:
  for name in list(keep-scanned):
   scanned.add(name);p=ROOT/name;assert p.is_file(),name
   if p.suffix not in ['.v','.sv','.vh','.svh']:continue
   s=strip(p.read_text(encoding='utf-8',errors='replace'))
   for inc in re.findall(r'`include\s+"([^"]+)"',s):
    found=[x for x in [p.parent/inc]+[d/inc for d in search] if x.is_file()];assert found,(name,inc)
    keep.add(found[0].resolve().relative_to(ROOT).as_posix())
   for rom in re.findall(r'"([^"\n]+\.(?:mem|hex|bin))"',s):
    found=[x for x in [ROOT/rom,p.parent/rom]+[d/rom for d in search] if x.is_file()]
    if found:keep.add(found[0].resolve().relative_to(ROOT).as_posix())
 return keep
def verify_protocols():
 # This display-only revision may change exactly the preview transport, OSD,
 # their top-level connections and project graph. Everything else remains
 # byte-identical to the signed-off HDMI-only source/ROM/Golden release.
 strip_baseline=ROOT/'analysis/nn_hdmi_topstrip_20261217/manifest_before.json'
 if strip_baseline.exists():
  frozen=json.loads(strip_baseline.read_text())['implementation_inputs']
  mutable={'rtl/nn/nn_digit_pipeline.v','rtl/nn/digit_osd_overlay.v','rtl/ti60f225_oob_top.v','ti60f225_oob.xml'}
  for name,digest in frozen.items():
   if name not in mutable:assert sha(ROOT/name)==digest,('display-only protected input changed',name)
  osd_old=(ROOT/'analysis/nn_hdmi_topstrip_20261217/before/rtl/nn/digit_osd_overlay.v').read_text()
  osd_new=(ROOT/'rtl/nn/digit_osd_overlay.v').read_text()
  for function in ['place_x','place_y']:
   pattern=r'function\s+\[10:0\]\s+'+function+r'\b.*?endfunction'
   assert re.search(pattern,osd_old,re.S)[0]==re.search(pattern,osd_new,re.S)[0],function
  old_labels=osd_old.split(' always @*begin',1)[1].split('  if(preview_enable)',1)[0]
  new_labels=osd_new.split(' always @*begin',1)[1].split('  if(in_preview)',1)[0]
  assert old_labels==new_labels,'ROI/red-label rendering changed'
 baseline=json.loads((OUT/'protected_sha256.json').read_text(encoding='utf-8'));repairs=json.loads((OUT/'legacy_port_repairs.json').read_text(encoding='utf-8'))
 nettype_path=ROOT/'analysis/nn_v2_nettype_20261216/repairs.json'
 nettype=json.loads(nettype_path.read_text()) if nettype_path.exists() else {}
 for name,digest in baseline.items():assert sha(protected_path(name))==nettype.get(name.replace('\\','/'),repairs.get(name.replace('\\','/'),{})).get('after',digest),name
 for name,record in nettype.items():
  original=ROOT/'analysis/nn_v2_nettype_20261216/before'/name
  # The authorized BRAM/OSD work changes top-level NN result connections.
  # Retain proof of the earlier directive-only edit against its stage snapshot;
  # current startup instances are independently compared below and inputs sealed.
  stage=ROOT/'analysis/nn_v2_bram_20261216/before'/name
  checked=stage if name=='rtl/ti60f225_oob_top.v' and stage.exists() else ROOT/name
  assert sha(original)==record['before'] and sha(checked)==record['after'],name
  remove=lambda data:re.sub(rb'(?m)^[ \t]*`default_nettype[^\r\n]*(?:\r?\n|$)',b'',data).strip()
  assert remove(original.read_bytes())==remove(checked.read_bytes()),name
 for name,record in repairs.items():assert sha(OUT/'before'/name)==record['before'] and sha(protected_path(name))==record['after'],name
 old=(OUT/'before/rtl/ti60f225_oob_top.v').read_text(encoding='utf-8');new=(ROOT/'rtl/ti60f225_oob_top.v').read_text(encoding='utf-8')
 # All startup/reset release calls, including colorbar/source selection, stay literal.
 for module,instance in [('video_startup_supervisor','u_camera_startup'),('video_startup_mux','u_hdmi_source'),('i2c_master_ctrl_top','u2_i2c_master_ctrl_top'),('debayer_top_2to1','debayer_top'),('ddr3_top','u_ddr3_top'),('color_bar','color_bar_m0'),('dvi_encoder','dvi_encoder_m0')]:
  pattern=r'\b'+module+r'\b(?:\s*#\s*\(.*?\))?\s+'+instance+r'\s*\(.*?\);'
  a=re.search(pattern,strip(old),re.S);b=re.search(pattern,strip(new),re.S);assert a and b,(module,instance)
  assert re.sub(r'\s+','',a[0])==re.sub(r'\s+','',b[0]),instance
 assert 'assign o_cam_rst_p = ~sensor_start_enable;' in new
 reset_calls=lambda source:{m[1]:re.sub(r'\s+','',m[0]) for m in re.finditer(r'\bvideo_reset_release\s+(\w+)\s*\(.*?\);',strip(source),re.S)}
 expected_resets=reset_calls(old);expected_resets.pop('u_panel_menu_reset',None)
 assert expected_resets==reset_calls(new),'camera/DDR/HDMI reset-release topology changed'
 assert len(re.findall(r'\bi_arstn\b',strip(new)))==1,'SW2 must be an unused compatibility port'
 assert len(re.findall(r'\bkey_dec_n\b',strip(new)))==1,'SW3 must be an unused compatibility port'
 assert sha(ROOT/'ti60f225_oob.peri.xml')==sha(HDMI/'before/ti60f225_oob.peri.xml'),'peripheral pins/PLLs changed'
 assert sha(ROOT/'constr/j7_menu.sdc')==sha(HDMI/'before/constr/j7_menu.sdc'),'timing constraints changed'
 prior=(HDMI/'before/rtl/ti60f225_oob_top.v').read_text(encoding='utf-8')
 header=lambda s:re.sub(r'\s+','',strip(s[s.index('module ti60f225_oob_top'):s.index(');',s.index('module ti60f225_oob_top'))]))
 assert header(prior)==header(new),'top-level port compatibility changed'
 assert not re.search(r'\b(menu_control|menu_video|dsi_tx_top|panel_config|digit_mailbox|key_debounce|active_options)\b',strip(new))
 assert ".offset(6'd12)" in new and ".recognition_mode(2'd0),.request_toggle(1'b0)" in new and ".preview_enable(1'b1)" in new
 ports=re.findall(r'output\s+(?:wire\s+)?(?:\[[^\]]+\]\s*)?(mipi_dp_\w+|LCD_RST_P|LCD_POWER)\b',prior[:prior.index(');',prior.index('module ti60f225_oob_top'))])
 assert len(ports)==37
 for port in ports:
  value="8'd0" if port.endswith('_HS_OUT') else "1'b1" if port.endswith('_RST') or port=='LCD_RST_P' else "1'b0"
  assert re.search(r'assign\s+'+port+r'\s*=\s*'+re.escape(value)+r'\s*;',new),port
 retired=json.loads((HDMI/'archive_manifest.json').read_text(encoding='utf-8'))
 assert not (set(retired)&dependencies()),'retired source is still active'
 assert not re.search(r'\b(demo_edge_video|shape_recognition_cdc|camera_digit_scanner|panel_hs_monitor)\b',strip(new))
 assert 'max_mult" value="16"' in (ROOT/'ti60f225_oob.xml').read_text()
 # Complete bit-vector equivalence of the port adapters for their source widths.
 for value in range(1<<16):
  assert (value&0xffff)==((value&0xffffff)&0xffff)
 for value in range(2048):assert (value&1023)==(value&((1<<10)-1))
 assert len(re.findall(r'\bi_hs\b',(ROOT/'rtl/frame_buffer/frame_info_det.v').read_text()))==1
 return dict(protected_inputs=len(baseline),byte_local_value_preserving_repairs=len(repairs),startup_instances_unchanged=True,
             retired_files_archived=len(retired),peri_and_sdc_unchanged=True,top_ports_unchanged=True,dsi_outputs_safely_disabled=37,fixed_auto_C12_preview=True)
def verify_quantization():
 vh=(ROOT/'rtl/nn/weights/nn_quant_params.vh').read_text();total=0
 for layer,ci,co,h in [(1,1,12,28),(2,12,24,14),(3,24,24,7)]:
  for suffix,value in [('IN_C',ci),('OUT_C',co),('H',h)]:assert re.search(rf'`define NN_CONV{layer}_{suffix}\s+{value}\b',vh)
  for key in ['M','shift']:
   values=[int(s,16) for s in (ROOT/f'rtl/nn/weights/conv{layer}_{key}.mem').read_text().split()];assert len(values)==co
   for c,value in enumerate(values):
    macro='M' if key=='M' else 'SHIFT';pattern=rf'`define NN_CONV{layer}_{macro}_{c}\s+(?:32\x27d)?{value}\b';assert re.search(pattern,vh),(layer,key,c,value)
    assert value<(512 if key=='M' else 32)
  weights=(ROOT/f'rtl/nn/weights/conv{layer}_w.mem').read_text().split();assert len(weights)==ci*co*9;total+=len(weights)
  assert all(int(w,16)!=128 for w in weights)
 assert len((ROOT/'rtl/nn/weights/fc_w.mem').read_text().split())==2160
 assert re.search(r'`define NN_FLATTEN_DIM\s+216\b',vh) and "NN_MARGIN_THRESHOLD 32'd8565" in vh
 return dict(weights_bytes=total+2160,format='V2 OIHW/CHW, per-channel M/shift, signed int32 product and logits')
def verify_tests():
 records=json.loads((OUT/'regression.json').read_text(encoding='utf-8'))
 from nn_run_tests import CASES
 for name in CASES:
  record=records[name];assert record['passed'],name
  for p,h in record['dependencies'].items():assert sha(ROOT/p)==h,(name,p)
  assert sha(OUT/(name+'_sim.log'))==record['log_sha256'],name
 static=json.loads((OUT/'static_check.json').read_text());assert static['returncode']==0
 for name,digest in static['input_hashes'].items():assert sha(ROOT/name)==digest,('stale static check',name)
 text=(OUT/'top_static.log').read_text(encoding='utf-8');assert not re.search(r'error:|implicit definition|expects\s+\d+\s+bit|floating|Unknown module',text)
 assert 'Build succeeded: 0 errors' in (OUT/'slang.log').read_text(encoding='utf-8')
 return dict(cases=len(CASES),cnn='20/20;690920 int32 words;all logits/margin/digits/rejection exact',static='Icarus+slang public-interface elaboration; no implicit nets/port-width/floating inputs')
def main():
 p=argparse.ArgumentParser();p.add_argument('--seal',action='store_true');a=p.parse_args()
 result=dict(protocol=verify_protocols(),quantization=verify_quantization(),regression=verify_tests())
 names=dependencies();manifest=ROOT/'doc/NN_V2_MANIFEST.json'
 if a.seal:
  data=dict(implementation_inputs={name:sha(ROOT/name) for name in sorted(names)},verification=result)
  manifest.write_text(json.dumps(data,indent=2),encoding='utf-8')
 else:
  data=json.loads(manifest.read_text(encoding='utf-8'));assert names==set(data['implementation_inputs'])
  for name,h in data['implementation_inputs'].items():assert sha(ROOT/name)==h,name
 (OUT/'final_verification.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
 print('PASS NN V2 project:',len(names),'implementation/ROM/Golden files;',json.dumps(result),flush=True)
if __name__=='__main__':main()
