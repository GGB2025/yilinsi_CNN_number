"""Prepare test metadata without changing published weights/Golden vectors."""
from pathlib import Path
import hashlib,json
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'analysis/nn_v2_rtl'
def main():
 OUT.mkdir(parents=True,exist_ok=True)
 index=json.loads((ROOT/'rtl/nn/sim_golden/index.json').read_text(encoding='utf-8'))
 assert len(index)==20
 (OUT/'golden_cases.txt').write_text(''.join(x['directory']+'\n' for x in index),encoding='ascii')
 (OUT/'case_result.mem').write_text(''.join(f'{v&0xffffffff:08x}\n' for x in index for v in [x['prediction'],x['margin']]),encoding='ascii')
 # Q24 floor reciprocals: denominator 0 is deliberately invalid/zero.
 (ROOT/'rtl/nn/reciprocal_q24.mem').write_text(''.join(f'{((1<<24)//d if d else 0):07x}\n' for d in range(2049)),encoding='ascii')
 print('Prepared 20 Golden cases and 2049-entry reciprocal ROM')
if __name__=='__main__':main()
