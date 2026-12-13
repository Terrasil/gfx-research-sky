"""Validate one complete landscape export. Run with the directory containing frames.csv."""
from pathlib import Path
import csv, sys, math
from PIL import Image

root = Path(sys.argv[1])
def records(name):
    with (root/name).open(encoding='utf-8', newline='') as f:
        return list(csv.DictReader(f))

frames = records('frames.csv')
errors = records('differences.csv')
assert len(frames)==8 and len(errors)==12
for scene in ('balloon-lake','aurora-fjord'):
    rows=[r for r in frames if r['scene']==scene]
    assert len(rows)==4 and len({r['method'] for r in rows})==4
    assert len({tuple(v for k,v in r.items() if k!='method') for r in rows})==1
    for r in rows:
        path = root / (scene+'-'+r['method']+'.png')
        with Image.open(path) as im:
            assert im.size==(int(r['width']), int(r['height']))
            im.verify()
    for label in ('lake','sky'):
        group=[r for r in errors if r['scene']==scene and r['region']==label]
        assert len(group)==3 and {r['method'] for r in group}=={r['method'] for r in rows[:3]}
        assert len({r['pixels'] for r in group})==1 and int(group[0]['pixels'])>0
        e={r['method']:float(r['linear_rgb_rmse_to_explicit_origin_aware']) for r in group}
        assert all(math.isfinite(x) and x>=0.0 for x in e.values())
        assert e['direction-only']>0.0
        if label=='sky': assert e['origin-aware-fixed-distance']<1e-6
print('PASS: 8 captures, two matched views, four methods and 12 regional comparisons')
