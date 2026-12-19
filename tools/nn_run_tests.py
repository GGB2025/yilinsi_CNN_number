"""Reproducible Icarus regression with source-bound result records."""
from concurrent.futures import ThreadPoolExecutor,as_completed
from pathlib import Path
import argparse,hashlib,json,subprocess,time
ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/'analysis/nn_v2_rtl'
CASES={
 'cnn':('tb_nn_digit_accel',['rtl/nn/nn_digit_accel.v','rtl/nn/tb_nn_digit_accel.v'],'PASS SUMMARY 20/20'),
 'preproc':('tb_digit_binarize_preproc',['rtl/nn/nn_binary_morph3.v','rtl/nn/digit_binarize_preproc.v','rtl/nn/tb_digit_binarize_preproc.v'],'PASS preproc 3/3'),
 'resizer':('tb_box_to_28x28_resizer',['rtl/nn/nn_reciprocal.v','rtl/nn/box_to_28x28_resizer.v','rtl/nn/tb_box_to_28x28_resizer.v'],'PASS SUMMARY resizer 30/30'),
 'pipeline':('tb_nn_digit_pipeline',['rtl/nn/nn_binary_morph3.v','rtl/nn/digit_binarize_preproc.v','rtl/nn/nn_reciprocal.v','rtl/nn/box_to_28x28_resizer.v','rtl/nn/nn_digit_accel.v','rtl/nn/nn_digit_vote.v','rtl/nn/nn_preview_store.v','rtl/nn/nn_digit_pipeline.v','rtl/ocr/digit_regions.v','rtl/nn/tb_nn_digit_pipeline.v'],'PASS end-to-end CCL'),
 'vote':('tb_nn_vote',['rtl/nn/nn_digit_vote.v','rtl/nn/tb_nn_vote.v'],'PASS per-slot auto vote'),
 'startup':('tb_camera_startup_nn',['rtl/edge/video_startup.v','rtl/nn/tb_camera_startup_nn.v'],'PASS camera_recovery'),
 'geometry':('tb_frame_geometry_nn',['rtl/frame_buffer/frame_info_det.v','rtl/nn/tb_frame_geometry_nn.v'],'PASS frame-buffer SMALL_TILES=0'),
 'display':('tb_nn_display',['rtl/nn/nn_preview_store.v','rtl/nn/digit_osd_overlay.v','rtl/nn/tb_nn_display.v'],'PASS HDMI original-color')}
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def dependencies(files):
 paths=[ROOT/p for p in files]+[ROOT/'rtl/nn/nn_glyph.vh',ROOT/'rtl/nn/nn_confidence.vh',ROOT/'rtl/nn/reciprocal_q24.mem']
 if any('tb_digit_binarize_preproc' in p for p in files):paths += [OUT/'preproc_rgb.mem',OUT/'preproc_expected.mem',OUT/'preproc_roi_expected.mem',ROOT/'tools/nn_prepare_frontend.py',ROOT/'nn_train/exp_v2_block_frontend/block_frontend.py']
 if any('tb_nn_digit_pipeline' in p for p in files):paths += [OUT/'pipeline_expected.mem',OUT/'pipeline_result.mem',OUT/'resizer/real_02.mem']
 paths += [p for p in (ROOT/'rtl/nn/weights').glob('*') if p.is_file()]
 paths += [p for p in (ROOT/'rtl/nn/sim_golden').rglob('*') if p.is_file()]
 return {p.relative_to(ROOT).as_posix():sha(p) for p in paths}
def run(name,reuse):
 top,files,marker=CASES[name];deps=dependencies(files);meta=OUT/(name+'_run.json');log=OUT/(name+'_sim.log')
 if reuse and meta.exists():
  old=json.loads(meta.read_text(encoding='utf-8'))
  if old['dependencies']==deps and old['log_sha256']==sha(log) and marker in log.read_text(encoding='utf-8'):return name,dict(old,reused=True)
 begin=time.time();cmd=['C:/iverilog/bin/iverilog.exe','-g2012','-I','rtl/nn','-I','rtl/nn/weights','-s',top,'-o',str(OUT/(name+'.vvp'))]+files
 with (OUT/(name+'_compile.log')).open('w',encoding='utf-8') as f:subprocess.run(cmd,cwd=ROOT,stdout=f,stderr=subprocess.STDOUT,check=True,timeout=120)
 with log.open('w',encoding='utf-8') as f:subprocess.run(['C:/iverilog/bin/vvp.exe','-i',str(OUT/(name+'.vvp'))],cwd=ROOT,stdout=f,stderr=subprocess.STDOUT,check=True,timeout=1800)
 text=log.read_text(encoding='utf-8');assert marker in text and 'FATAL' not in text,name
 result=dict(passed=True,dependencies=deps,log_sha256=sha(log),seconds=round(time.time()-begin,2),compiler=cmd,reused=False)
 meta.write_text(json.dumps(result,indent=2),encoding='utf-8');return name,result
def main():
 p=argparse.ArgumentParser();p.add_argument('--reuse',action='store_true');p.add_argument('--cases',nargs='+',choices=list(CASES),default=list(CASES));a=p.parse_args();results={}
 with ThreadPoolExecutor(max_workers=3) as pool:
  futures=[pool.submit(run,name,a.reuse) for name in a.cases]
  for future in as_completed(futures):
   name,result=future.result();results[name]=result;print('PASS',name,'reused='+str(result['reused']),flush=True)
 existing=json.loads((OUT/'regression.json').read_text()) if (OUT/'regression.json').exists() else {};existing={k:v for k,v in existing.items() if k in CASES};existing.update(results)
 (OUT/'regression.json').write_text(json.dumps(existing,indent=2),encoding='utf-8')
 print('PASS regression',','.join(sorted(results)),flush=True)
if __name__=='__main__':main()
