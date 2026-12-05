# -*- coding: utf-8 -*-
"""Batch driver for model B fits (independent per-coordinate probe random intercepts).

Runs experiment/stats_ilr_b/scripts/fit_b.R once per tag under the pinned R 4.4.1 /
brms 2.23.0 / rstan 2.32.7 toolchain, with a small process pool (each fit itself runs
4 Stan chains on 4 cores).  Skips tags whose mvb_fit_<tag>.rds already exists.

Usage (from the repository root, with experiment/.venv-stats):
    python experiment/stats_ilr_b/scripts/run_fits.py --max-parallel 3
    python experiment/stats_ilr_b/scripts/run_fits.py --tags qwen3-8b,gemma4-e2b
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed

HERE = os.path.dirname(os.path.abspath(__file__))
ILR_B = os.path.dirname(HERE)                    # experiment/stats_ilr_b
ROOT = os.path.dirname(os.path.dirname(ILR_B))   # repository root
RES = os.path.join(ILR_B, 'results_f32_20261204')
LOGS = os.path.join(ILR_B, 'logs_f32_20261204')

R_HOME = r'E:\R\R-4.4.1'
RTOOLS = r'E:\R\rtools45'
RSCRIPT = os.path.join(R_HOME, 'bin', 'x64', 'Rscript.exe')
FIT_SCRIPT = os.path.join(HERE, 'fit_b.R')

MAIN_DATA = os.path.join(ROOT, 'experiment', 'stats_ilr', 'data')
ARETE_DATA = os.path.join(ROOT, 'experiment', 'stats_ilr', 'data')

MAIN_TAGS = [
    'gemma4-12b', 'gemma4-e2b', 'gemma4-e4b',
    'qwen3-0.6b', 'qwen3-4b', 'qwen3-8b', 'qwen3-14b',
    'qwen3.5-0.8b', 'qwen3.5-2b', 'qwen3.5-9b',
    'qwen3.6-27b', 'qwen3.8-27b',
]
ALL_TAGS = MAIN_TAGS + ['arete-27b']


def data_file(tag: str) -> str:
    if tag == 'arete-27b':
        return os.path.join(ARETE_DATA, 'ilr_items_arete-27b.csv')
    return os.path.join(MAIN_DATA, f'ilr_items_{tag}.csv')


def env_for(tag: str, chains: int, iter_n: int, warmup: int, cores: int,
            seed: int, adapt_delta: float, max_treedepth: int) -> dict:
    env = os.environ.copy()
    env['R_HOME'] = R_HOME
    env['RTOOLS45_HOME'] = RTOOLS
    env['PATH'] = os.pathsep.join([
        os.path.join(RTOOLS, 'usr', 'bin'),
        os.path.join(RTOOLS, 'x86_64-w64-mingw32.static.posix', 'bin'),
        os.path.join(R_HOME, 'bin', 'x64'),
        env.get('PATH', ''),
    ])
    env['ILRB_TAG'] = tag
    env['ILRB_DATA_FILE'] = data_file(tag).replace('\\', '/')
    env['ILRB_OUT'] = RES.replace('\\', '/')
    env['ILRB_CHAINS'] = str(chains)
    env['ILRB_ITER'] = str(iter_n)
    env['ILRB_WARMUP'] = str(warmup)
    env['ILRB_CORES'] = str(cores)
    env['ILRB_SEED'] = str(seed)
    env['ILRB_ADAPT_DELTA'] = str(adapt_delta)
    env['ILRB_MAX_TREEDEPTH'] = str(max_treedepth)
    return env


def fit_one(tag: str, chains: int, iter_n: int, warmup: int, cores: int,
            seed: int, adapt_delta: float, max_treedepth: int) -> tuple[str, int, float]:
    os.makedirs(LOGS, exist_ok=True)
    log = os.path.join(LOGS, f'fit_b_{tag}.log')
    env = env_for(tag, chains, iter_n, warmup, cores, seed, adapt_delta, max_treedepth)
    t0 = time.time()
    with open(log, 'w', encoding='utf-8', errors='replace') as fh:
        proc = subprocess.run([RSCRIPT, FIT_SCRIPT], env=env, cwd=ROOT,
                              stdout=fh, stderr=subprocess.STDOUT)
    return tag, proc.returncode, time.time() - t0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--tags', default='')
    ap.add_argument('--max-parallel', type=int, default=3)
    ap.add_argument('--chains', type=int, default=4)
    ap.add_argument('--iter', type=int, default=2000)
    ap.add_argument('--warmup', type=int, default=1000)
    ap.add_argument('--cores', type=int, default=4)
    ap.add_argument('--seed', type=int, default=20261124)
    ap.add_argument('--adapt-delta', type=float, default=0.95)
    ap.add_argument('--max-treedepth', type=int, default=12)
    args = ap.parse_args()

    os.makedirs(RES, exist_ok=True)
    if args.tags:
        tags = [t.strip() for t in args.tags.split(',') if t.strip()]
    else:
        tags = list(ALL_TAGS)
    todo = [t for t in tags
            if not os.path.exists(os.path.join(RES, f'mvb_fit_{t}.rds'))]
    print(f'{len(todo)} / {len(tags)} tags to fit '
          f'(max_parallel={args.max_parallel}, chains={args.chains}, '
          f'iter={args.iter}, warmup={args.warmup}, cores={args.cores})', flush=True)
    if not todo:
        return 0

    failures = []
    with ThreadPoolExecutor(max_workers=args.max_parallel) as ex:
        futs = {ex.submit(fit_one, t, args.chains, args.iter, args.warmup,
                          args.cores, args.seed, args.adapt_delta,
                          args.max_treedepth): t for t in todo}
        for fut in as_completed(futs):
            tag = futs[fut]
            try:
                tag, rc, secs = fut.result()
            except Exception as exc:  # noqa: BLE001
                failures.append((tag, f'EXC {exc}'))
                print(f'FAIL {tag}: {exc}', flush=True)
                continue
            status = 'OK' if rc == 0 else f'FAIL rc={rc}'
            print(f'{status} {tag} ({secs / 60:.1f} min)', flush=True)
            if rc != 0:
                failures.append((tag, f'rc={rc}'))
    if failures:
        print('FAILURES:', failures, flush=True)
        return 1
    print('ALL DONE', flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
