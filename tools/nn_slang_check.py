"""Additional whole-design SystemVerilog semantic diagnostics, read-only."""
from pathlib import Path
import json,sys
ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/'analysis/nn_v2_rtl'
sys.path.insert(0,str(OUT/'pylibs'))
from pyslang.driver import Driver
data=json.loads((OUT/'static_check.json').read_text(encoding='utf-8'))
# Translate the already reviewed Icarus compilation list into slang options.
old=data['command']; args=['slang','--top','ti60f225_oob_top','--timescale=1ns/1ps','--error-limit=0'];i=0
while i<len(old):
 a=old[i]
 if a=='-I':args+=['-I',old[i+1]];i+=2
 elif a.endswith(('.v','.sv')):args.append(a);i+=1
 else:i+=1
driver=Driver();driver.addStandardArgs();driver.setTerminalColorsEnabled(False)
command=' '.join('"'+a.replace('\\','/')+'"' for a in args)
assert driver.parseCommandLine(command)
assert driver.processOptions()
assert driver.parseAllSources()
ok=driver.runFullCompilation()
print('SLANG full semantic compilation:',ok)
raise SystemExit(0 if ok else 1)
