"""Reject any EFX-0657 in NN, tiled preprocessing or the OSD hierarchy."""
from pathlib import Path
import json,sys
folder=Path(sys.argv[1]);text=(folder/'map_console.log').read_text(encoding='utf-8',errors='replace')
warnings=[line for line in text.splitlines() if '[EFX-0657]' in line]
core=[line for line in warnings if any(p in line for p in ['u_digit_pipeline/','u_digit_preproc/','u_digit_osd/'])]
result=dict(passed=not core,core_warning_count=len(core),core_warnings=core,
            other_warnings=[line for line in warnings if line not in core])
(folder/'nn_ram_inference_acceptance.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps(result,indent=2));raise SystemExit(2 if core else 0)
