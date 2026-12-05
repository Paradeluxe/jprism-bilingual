# -*- coding: utf-8 -*-
"""Run the core mixed-model stages with a content-addressed result cache.

The cache key covers the R scripts (so any formula/contrast edit changes it),
the input data files, and the R/lme4/lmerTest/emmeans versions.  When the key
matches, the saved result CSVs are restored and the stage is not re-run.

Usage
-----
    python experiment/stats_mixed/run_cached.py            # cache hit or run
    python experiment/stats_mixed/run_cached.py --force    # re-run all stages
    python experiment/stats_mixed/run_cached.py --stage results
    python experiment/stats_mixed/run_cached.py --seed     # cache current outputs
    python experiment/stats_mixed/run_cached.py --check    # verify cache only
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CACHE_VERSION = '2026-11-23.1'
CACHE_ROOT = HERE / 'cache'
RES = HERE / 'results'
DEFAULT_RSCRIPT = r'E:\R\R-4.4.1\bin\Rscript.exe'

STAGES = [
    {
        'name': 'selection',
        'scripts': ['run_barr_selection.R'],
        'inputs': ['data/item_level_core.csv', 'data/blackout_exclusive.csv',
                   'data/overlap_long_stw.csv'],
        'outputs': ['barr_model_selection.csv', 'barr_terms.csv'],
        'description': 'Barr random-structure selection and selected terms',
    },
    {
        'name': 'results',
        'scripts': ['run_barr_results.R'],
        'inputs': ['data/item_level_core.csv', 'data/blackout_exclusive.csv',
                   'data/overlap_long_stw.csv', 'results/barr_model_selection.csv'],
        'outputs': ['barr_contrasts.csv', 'barr_simple_interactions.csv',
                    'barr_terms_selected.csv', 'barr_cell_means.csv'],
        'description': 'Final LMM contrasts, simple interactions, terms, cell means',
    },
    {
        'name': 'identity_blackout',
        'scripts': ['_single_blackout_tests.R'],
        'inputs': ['data/blackout_exclusive.csv'],
        'outputs': ['single_blackout_identity_tests.csv'],
        'description': 'Single-blackout identity tests',
    },
    {
        'name': 'identity_survivor',
        'scripts': ['_single_survivor_tests.R'],
        'inputs': ['data/blackout_exclusive.csv'],
        'outputs': ['single_survivor_identity_tests.csv'],
        'description': 'Single-survivor identity tests',
    },
]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def r_environment(rscript: str) -> dict:
    expr = ("cat(paste(R.version.string, as.character(packageVersion('lme4')), "
            "as.character(packageVersion('lmerTest')), "
            "as.character(packageVersion('emmeans')), sep = '|'))")
    try:
        out = subprocess.check_output([rscript, '-e', expr], text=True,
                                      stderr=subprocess.STDOUT, timeout=60).strip()
    except Exception as exc:  # noqa: BLE001 - environment is informational
        out = f'unavailable: {exc}'
    return {'rscript': rscript, 'r': out}


def stage_key(stage: dict, env: dict) -> str:
    rec = {
        'cache_version': CACHE_VERSION,
        'stage': stage['name'],
        'env': env,
        'scripts': {n: sha256(HERE / n) for n in stage['scripts']},
        'inputs': {n: sha256(HERE / n) for n in stage['inputs']},
    }
    return hashlib.sha256(json.dumps(rec, sort_keys=True).encode()).hexdigest()


def cache_dir(stage: dict, key: str) -> Path:
    return CACHE_ROOT / stage['name'] / key


def cache_valid(stage: dict, key: str) -> bool:
    cdir = cache_dir(stage, key)
    man = cdir / 'manifest.json'
    if not man.exists():
        return False
    try:
        data = json.loads(man.read_text(encoding='utf-8'))
    except Exception:  # noqa: BLE001
        return False
    if data.get('key') != key:
        return False
    for name, digest in data.get('outputs', {}).items():
        p = cdir / name
        if not p.exists() or sha256(p) != digest:
            return False
    return True


def restore(stage: dict, key: str) -> None:
    cdir = cache_dir(stage, key)
    RES.mkdir(parents=True, exist_ok=True)
    for name in stage['outputs']:
        src = cdir / name
        dst = RES / name
        if not dst.exists() or sha256(dst) != sha256(src):
            shutil.copy2(src, dst)
    print(f'  [cache hit] {stage["name"]}: {key[:16]} -> {", ".join(stage["outputs"])}')


def save(stage: dict, key: str, env: dict) -> None:
    cdir = cache_dir(stage, key)
    cdir.mkdir(parents=True, exist_ok=True)
    outs = {}
    for name in stage['outputs']:
        src = RES / name
        if not src.exists():
            raise SystemExit(f'missing stage output: {src}')
        shutil.copy2(src, cdir / name)
        outs[name] = sha256(src)
    manifest = {
        'stage': stage['name'],
        'key': key,
        'cache_version': CACHE_VERSION,
        'created_at': datetime.now(timezone.utc).isoformat(),
        'env': env,
        'scripts': {n: sha256(HERE / n) for n in stage['scripts']},
        'inputs': {n: sha256(HERE / n) for n in stage['inputs']},
        'outputs': outs,
        'description': stage['description'],
    }
    (cdir / 'manifest.json').write_text(json.dumps(manifest, indent=2, sort_keys=True) + '\n',
                                        encoding='utf-8')
    print(f'  [cached]    {stage["name"]}: {key[:16]} -> {", ".join(stage["outputs"])}')


def run_stage(stage: dict, rscript: str) -> None:
    for script in stage['scripts']:
        print(f'  [run]       {script}')
        subprocess.run([rscript, str(HERE / script)], cwd=str(ROOT), check=True)


def seed(stage: dict, key: str, env: dict) -> None:
    cdir = cache_dir(stage, key)
    cdir.mkdir(parents=True, exist_ok=True)
    outs = {}
    for name in stage['outputs']:
        src = RES / name
        if not src.exists():
            raise SystemExit(f'cannot seed, missing output: {src}')
        shutil.copy2(src, cdir / name)
        outs[name] = sha256(src)
    manifest = {
        'stage': stage['name'],
        'key': key,
        'cache_version': CACHE_VERSION,
        'created_at': datetime.now(timezone.utc).isoformat(),
        'env': env,
        'scripts': {n: sha256(HERE / n) for n in stage['scripts']},
        'inputs': {n: sha256(HERE / n) for n in stage['inputs']},
        'outputs': outs,
        'description': stage['description'],
        'seed': True,
    }
    (cdir / 'manifest.json').write_text(json.dumps(manifest, indent=2, sort_keys=True) + '\n',
                                        encoding='utf-8')
    print(f'  [seeded]    {stage["name"]}: {key[:16]} -> {", ".join(stage["outputs"])}')


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--stage', help='comma-separated stage names')
    ap.add_argument('--force', action='store_true', help='ignore cache and re-run')
    ap.add_argument('--seed', action='store_true', help='cache current outputs without running')
    ap.add_argument('--check', action='store_true', help='only verify cache validity')
    ap.add_argument('--rscript', default=os.environ.get('RSCRIPT', DEFAULT_RSCRIPT))
    args = ap.parse_args()

    stages = STAGES
    if args.stage:
        wanted = {s.strip() for s in args.stage.split(',') if s.strip()}
        stages = [s for s in STAGES if s['name'] in wanted]
        missing = wanted - {s['name'] for s in stages}
        if missing:
            raise SystemExit(f'unknown stage(s): {", ".join(sorted(missing))}')

    env = r_environment(args.rscript)
    print(f'R: {env["r"]}')
    print(f'cache: {CACHE_ROOT}')
    print(f'cache version: {CACHE_VERSION}')
    rc = 0
    for stage in stages:
        key = stage_key(stage, env)
        print(f'[{stage["name"]}] key {key[:16]}')
        if not args.force:
            if cache_valid(stage, key):
                if args.check:
                    print(f'  [ok]        {stage["name"]} cache valid')
                else:
                    restore(stage, key)
                continue
            if args.check:
                print(f'  [missing]   {stage["name"]} cache miss {key[:16]}')
                rc = 1
                continue
        if args.seed:
            seed(stage, key, env)
            continue
        run_stage(stage, args.rscript)
        save(stage, key, env)
    return rc


if __name__ == '__main__':
    raise SystemExit(main())
