"""Stop before P&R when the mapped netlist already exceeds Ti60 capacity.

These are synthesis primitives, not post-route physical utilization.
"""
from pathlib import Path
import json
import re
import sys

folder = Path(sys.argv[1])
report = folder / 'ti60f225_oob.map.rpt'
text = report.read_text(encoding='utf-8', errors='replace')
summary = text.split('### ### Resource Summary (begin) ### ### ###')[-1]
cells = {name: int(count) for name, count in
         re.findall(r'^(EFX_\w+)\s*:\s*(\d+)\s*$', summary, re.M)}
assert 'EFX_LUT4' in cells and 'EFX_RAM10' in cells, 'Incomplete mapping report'
ram = cells.get('EFX_RAM10', 0) + cells.get('EFX_DPRAM10', 0)
violations = []
if ram > 256:
    violations.append(f'Mapped RAM10 + DPRAM10 demand {ram} exceeds 256 memory blocks')
if cells['EFX_LUT4'] > 60800:
    violations.append(f'Mapped LUT4 demand {cells["EFX_LUT4"]} exceeds 60800 XLR LUT sites')
result = dict(stage='synthesis_mapping', post_route=False, cells=cells,
              ram10_demand=ram, ram10_capacity=256, xlr_capacity=60800,
              violations=violations, passed=not violations)
(folder / 'nn_map_resource_acceptance.json').write_text(
    json.dumps(result, indent=2), encoding='utf-8')
print(json.dumps(result, indent=2))
raise SystemExit(2 if violations else 0)
