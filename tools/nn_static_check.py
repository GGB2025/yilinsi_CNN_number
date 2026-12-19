"""Full active-project elaboration. Encrypted IP uses exact public port headers.

This checks bindings, not protected IP implementation or Efinity timing.
"""
from pathlib import Path
import hashlib,json,re,subprocess,xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/'analysis/nn_v2_rtl'
def strip(s):return re.sub(r'/\*.*?\*/|//[^\n]*','',s,flags=re.S)
def source_list():
 tree=ET.parse(ROOT/'ti60f225_oob.xml');paths=[]
 for e in tree.iter():
  tag=e.tag.rsplit('}',1)[-1]
  if tag=='design_file' and e.get('name','').endswith(('.v','.sv')):paths.append(ROOT/e.get('name'))
  if tag=='ip':
   base=ROOT/e.get('path');name=e.get('instance_name');paths.append(base.parent/(name+'.sv'))
 return paths
def public_stub(p):
 raw=p.read_text(encoding='utf-8',errors='replace');s=strip(raw);m=re.search(r'\bmodule\s+\w+',s);assert m,p
 end=s.index(';',m.end());header=s[m.start():end+1]
 prefix='\n'.join(re.findall(r'^\s*`include[^\n]+',s[:m.start()],flags=re.M))
 if not re.search(r'\b(input|output|inout)\b',header):
  directions=re.findall(r'\b(?:input|output|inout|parameter)\b[^;]+;',s[end+1:s.index('`pragma protect')])
  header+='\n'+'\n'.join(directions)
 return prefix+'\n'+header+'\nendmodule\n'
def main():
 paths=source_list();actual=[];stubs=[];compat=[];shadow=OUT/'public_ip_interfaces';shadow.mkdir(exist_ok=True)
 for p in paths:
  assert p.is_file(),p
  raw=p.read_text(encoding='utf-8',errors='replace')
  if '`pragma protect' in raw:
   q=shadow/(p.stem+'.v');q.write_text(public_stub(p),encoding='utf-8');actual.append(q);stubs.append(p.relative_to(ROOT).as_posix())
  else:
   normalized=re.sub(r'(module\s+\w+)\s*#\(\s*\)\s*\(',r'\1 (',raw)
   # Efinity accepts this legacy unsized concatenation; standardize its
   # existing 32-bit integer arithmetic ONLY in the read-only compiler shadow.
   normalized=normalized.replace('ddr_awlen+1,','ddr_awlen+32\'d1,').replace('ddr_awlen + 1,','ddr_awlen + 32\'d1,')
   normalized=normalized.replace('(ddr_awlen+1)',"(ddr_awlen+32'd1)")
   if normalized!=raw:
    q=shadow/(p.stem+'_syntax_compat.v');q.write_text(normalized,encoding='utf-8');actual.append(q);compat.append(p.relative_to(ROOT).as_posix())
   else:actual.append(p)
 includes=sorted({ROOT,ROOT/'rtl',ROOT/'rtl/nn',ROOT/'rtl/nn/weights',ROOT/'rtl/ocr',ROOT/'rtl/menu',ROOT/'rtl/edge'}|{p.parent for p in paths})
 cmd=['C:/iverilog/bin/iverilog.exe','-g2012','-Wall','-Wimplicit','-Wportbind','-s','ti60f225_oob_top','-o',str(OUT/'top_static.vvp')]
 for p in includes:cmd+=['-I',str(p)]
 cmd += [str(p) for p in actual]
 result=subprocess.run(cmd,cwd=ROOT,capture_output=True,text=True,encoding='utf-8',errors='replace')
 (OUT/'top_static.log').write_text(result.stdout+result.stderr,encoding='utf-8')
 diagnostics=result.stdout+result.stderr
 bad_binding=bool(re.search(r'implicit definition|expects\s+\d+\s+bit|floating|Unknown module',diagnostics))
 exit_code=result.returncode or (2 if bad_binding else 0)
 from nn_verify_project import dependencies
 inputs={name:hashlib.sha256((ROOT/name).read_bytes()).hexdigest() for name in dependencies() if Path(name).suffix in ['.v','.sv','.vh','.svh','.xml','.sdc']}
 info=dict(returncode=exit_code,compiler_returncode=result.returncode,source_files=len(paths),input_hashes=inputs,encrypted_public_header_stubs=stubs,empty_parameter_list_syntax_compat=compat,scope='all active plaintext RTL plus exact protected vendor port headers; no encrypted implementation simulation or Efinity synthesis claimed',command=cmd)
 (OUT/'static_check.json').write_text(json.dumps(info,indent=2),encoding='utf-8')
 print('static exit',exit_code,'sources',len(paths),'encrypted interfaces',len(stubs))
 print((result.stdout+result.stderr)[-12000:])
 raise SystemExit(exit_code)
if __name__=='__main__':main()
