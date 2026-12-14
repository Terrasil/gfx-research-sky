#!/usr/bin/env python3
"""Validate complete LGARR experiments and produce paired, per-case performance tables."""
import argparse
import csv
import math
from collections import defaultdict
from pathlib import Path
from statistics import median


def rows(path):
    with path.open(newline='', encoding='utf-8-sig') as f:
        return list(csv.DictReader(f))


def write(path, data):
    if not data:
        return
    with path.open('w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, fieldnames=list(data[0])); w.writeheader(); w.writerows(data)


def check(condition, message):
    if not condition:
        raise ValueError(message)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('directory', type=Path)
    root = parser.parse_args().directory
    manifest = dict(line.split('=', 1) for line in (root/'manifest.txt').read_text().splitlines() if '=' in line)
    check(manifest.get('completed') == '1' and manifest.get('lgarr_schema') == '4', 'Incomplete or wrong experiment')
    cases = rows(root/'lgarr_cases.csv'); raw = rows(root/'raw.csv'); summary = rows(root/'summary.csv')
    quality = rows(root/'lgarr_quality.csv'); reuse = rows(root/'lgarr_reuse.csv'); captures = rows(root/'captures.csv')
    planned = {r['case_id']:r for r in cases}; summaries = {r['case_id']:r for r in summary}
    check(len(planned)==len(cases)==len(summaries)==len(summary)==int(manifest['planned_cases']), 'Duplicate/missing case')
    check(set(planned)==set(summaries), 'Summary case mismatch')
    samples = defaultdict(dict)
    for r in raw:
        key=r['case_id']; i=int(r['sample']); t=float(r['gpu_ms'])
        check(key in planned and i not in samples[key] and math.isfinite(t) and t>0, 'Invalid raw sample')
        samples[key][i]=t
    for key,c in planned.items():
        expected=int(c['expected_samples']); s=summaries[key]
        check(set(samples[key])==set(range(expected)), f'Incomplete timing {key}')
        check(int(s['samples'])==expected and s['resolution_matched']=='1',f'Bad summary {key}')
        check(all(s[k]==c[k] for k in ('width','height','method','pair_id','sky_mode','sweep')),f'Metadata mismatch {key}')
        check(math.isclose(float(s['median_ms']),median(samples[key].values()),rel_tol=1e-8,abs_tol=1e-9),f'Median mismatch {key}')
    stage_samples=defaultdict(dict)
    for r in rows(root/'lgarr_stages.csv'):
        key=r['case_id']; i=int(r['sample']); total,atlas,resolve=(float(r[x]) for x in ('total_ms','atlas_ms','resolve_ms'))
        check(key in samples and i in samples[key] and i not in stage_samples[key], 'Invalid stage sample')
        check(all(math.isfinite(x) and x>=0 for x in (total,atlas,resolve)), 'Nonfinite/negative stage')
        check(math.isclose(total,samples[key][i],rel_tol=1e-8,abs_tol=1e-9) and math.isclose(total,atlas+resolve,rel_tol=1e-8,abs_tol=1e-9), 'Stage sum mismatch')
        check(planned[key]['method'] in ('direction-atlas','layer-reprojection','lgarr') or atlas==0, 'Unexpected atlas timing')
        stage_samples[key][i]=(atlas,resolve)
    check(set(stage_samples)==set(samples) and all(set(stage_samples[k])==set(samples[k]) for k in samples),'Incomplete stage samples')
    qkeys=set()
    for q in quality:
        key=q['case_id']; check(key in planned and planned[key]['quality']=='1', 'Unexpected quality row')
        ident=(key,q['reference'],q['region']);check(ident not in qkeys,'Duplicate quality row');qkeys.add(ident)
        check(int(q['invalid_channels'])==0,'Non-finite HDR: '+key)
        if int(q['pixels']):
            check(math.isfinite(float(q['rmse'])) and float(q['rmse'])>=0,'Invalid quality metric '+key)
    expected_q={(c['case_id'],ref,reg) for c in cases if c['quality']=='1' and c['method']!='origin-aware-fixed-distance'
                for ref in (['matched-direct'] if c['method']=='high-sample-reference' else ['matched-direct','high-sample']) for reg in ['sky','objects','full']}
    check(qkeys==expected_q,'Missing/extra quality rows')
    reuse_keys=set(); rates=[]
    for r in reuse:
        key=r['case_id'];ident=(key,r['region']);check(ident not in reuse_keys,'Duplicate reuse row');reuse_keys.add(ident)
        n=int(r['pixels']);ce,cr,ae,ar=(int(r[x]) for x in ('cloud_eligible','cloud_reused','aurora_eligible','aurora_reused'))
        check(0<=cr<=ce<=n and 0<=ar<=ae<=n,'Invalid reuse counts '+key)
        rates.append(dict(r,cloud_reuse_fraction=cr/ce if ce else '',aurora_reuse_fraction=ar/ae if ae else ''))
    expected_r={(c['case_id'],region) for c in cases if c['method'] in ('direction-atlas','layer-reprojection','lgarr') for region in ('sky','objects')}
    check(reuse_keys==expected_r,'Missing/extra reuse rows')
    work = rows(root/'ray_work.csv'); workkeys=set(); work_summary=[]
    for r in work:
        k=r['case_id']; ident=(k,r['region']); check(ident not in workkeys,'Duplicate ray-work row');workkeys.add(ident)
        check(k in planned and r['method']==planned[k]['method'],'Ray-work method mismatch')
        n,lm,ls,ac,ast=(int(r[x]) for x in ('pixels','light_marches','light_sites','aurora_coordinates','aurora_steps'))
        check(min(n,lm,ls,ac,ast)>=0 and ac<=3*ast,'Invalid ray-work counts')
        if r['method']!='adaptive-ray':check(lm==ls,'Direct light count mismatch')
        work_summary.append(dict(r,light_marches_per_site=lm/ls if ls else '',aurora_coordinates_per_step=ac/ast if ast else ''))
    expected_w={(c['case_id'],region) for c in cases if c['quality']=='1' and c['method'] in ('origin-aware-fixed-distance','shared-boundary','adaptive-ray','factorized-ray') for region in ('sky','objects')}
    check(workkeys==expected_w,'Missing/extra ray-work rows')
    write(root/'ray_work_summary.csv',work_summary)
    expected_c={c['case_id'] for c in cases if c['capture']=='1'}
    check({c['case_id'] for c in captures}==expected_c and len(captures)==len(expected_c),'Missing captures')
    for r in captures:
        path=root/r['pfm']; check(bool(r['pfm']) and path.is_file(),'Missing PFM '+r['case_id'])
        with path.open('rb') as f:
            check(f.readline().strip()==b'PF','Invalid HDR header')
            w,h=map(int,f.readline().split()); scale=float(f.readline()); offset=f.tell()
        check(w==int(r['width']) and h==int(r['height']) and scale==-1.0 and path.stat().st_size==offset+w*h*12,'Invalid PFM payload')
    groups=defaultdict(dict)
    for c in cases:
        if c['sweep']=='lgarr_timing':groups[c['pair_id']][c['method']]=c
    paired=[]
    for pair,g in groups.items():
        check(set(g)=={'origin-aware-fixed-distance','direction-atlas','layer-reprojection','lgarr','shared-boundary','adaptive-ray','factorized-ray'},'Incomplete paired timing '+pair)
        baseline=median(samples[g['origin-aware-fixed-distance']['case_id']].values())
        for method,c in g.items():
            if method=='origin-aware-fixed-distance':continue
            v=median(samples[c['case_id']].values())
            paired.append(dict(pair_id=pair,method=method,sky_mode=c['sky_mode'],width=c['width'],height=c['height'],
                radius=c['sky_radius'],reflections=c['reflections'],atlas_bytes=c['atlas_bytes'],baseline_ms=baseline,method_ms=v,
                atlas_median_ms=median(x[0] for x in stage_samples[c['case_id']].values()),
                resolve_median_ms=median(x[1] for x in stage_samples[c['case_id']].values()),speedup=baseline/v))
    write(root/'lgarr_paired.csv',paired);write(root/'lgarr_reuse_rates.csv',rates)
    print(f'Validated {len(cases)} cases, {len(raw)} timing samples, {len(quality)} quality rows, {len(reuse)} reuse rows, {len(captures)} HDR captures.')
    for name in ('factorized-ray','adaptive-ray'):
        s=[r['speedup'] for r in paired if r['method']==name]
        if s:print(f'{name} median paired speedup: {median(s):.4f}x; range {min(s):.4f}–{max(s):.4f}x; faster {sum(v>1 for v in s)}/{len(s)}.')

if __name__=='__main__':main()
