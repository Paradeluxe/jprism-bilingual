# -*- coding: utf-8 -*-
"""Run scripts/analyze_b.R (fixed effects, diagnostics, joint Wald tests, marginal
ILR contrasts, variance components) for every finished model-B fit.

Usage (from the repository root):
    python experiment/stats_ilr_b/scripts/run_analysis.py
    python experiment/stats_ilr_b/scripts/run_analysis.py --tags qwen3.5-2b
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ILR_B = os.path.dirname(HERE)
ROOT = os.path.dirname(os.path.dirname(ILR_B))
RES = os.path.join(ILR_B, 'results')
LOGS = os.path.join(ILR_B, 'logs')

R_HOME = r'E:\R\R-4.4.1'
RTOOLS = r'E:\R\rtools45'
RSCRIPT = os.path.join(R_HOME, 'bin', 'x64', 'Rscript.exe')
ANALYZE_SCRIPT = os.path.join(HERE, 'analyze_b.R')

TAGS = [
    'gemma4-12b', 'gemma4-e2b', 'gemma4-e4b',
    'qwen3-0.6b', 'qwen3-4b', 'qwen3-8b', 'qwen3-14b',
    'qwen3.5-0.8b', 'qwen3.5-2b', 'qwen3.5-9b',
    'qwen3.6-27b', 'qwen3.8-27b', 'arete-27b',
]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--tags', default='')
    ap.add_argument('--force', action='store_true')
    args = ap.parse_args()
    tags = ([t.strip() for t in args.tags.split(',') if t.strip()]
            if args.tags else TAGS)

    env = os.environ.copy()
    env['R_HOME'] = R_HOME
    env['RTOOLS45_HOME'] = RTOOLS
    env['PATH'] = os.pathsep.join([
        os.path.join(RTOOLS, 'usr', 'bin'),
        os.path.join(RTOOLS, 'x86_64-w64-mingw32.static.posix', 'bin'),
        os.path.join(R_HOME, 'bin', 'x64'),
        env.get('PATH', ''),
    ])
    env['ILRB_OUT'] = RES.replace('\\', '/')
    env['ILRB_PREFIX'] = 'mvb'
    os.makedirs(LOGS, exist_ok=True)

    failures = []
    for tag in tags:
        fit = os.path.join(RES, f'mvb_fit_{tag}.rds')
        if not os.path.exists(fit):
            print(f'SKIP {tag}: no fit')
            continue
        done = os.path.join(RES, f'mvb_joint_{tag}.csv')
        if os.path.exists(done) and not args.force:
            print(f'SKIP {tag}: already analysed')
            continue
        env['ILRB_TAG'] = tag
        env['ILRB_FIT'] = fit.replace('\\', '/')
        log = os.path.join(LOGS, f'analyze_b_{tag}.log')
        print(f'ANALYZE {tag} ...', flush=True)
        with open(log, 'w', encoding='utf-8', errors='replace') as fh:
            rc = subprocess.run([RSCRIPT, ANALYZE_SCRIPT], env=env, cwd=ROOT,
                                stdout=fh, stderr=subprocess.STDOUT).returncode
        if rc == 0:
            print(f'  OK {tag}', flush=True)
        else:
            print(f'  FAIL {tag} rc={rc} (see {log})', flush=True)
            failures.append((tag, rc))
    if failures:
        print('FAILURES:', failures, flush=True)
        return 1
    print('ANALYSIS DONE', flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
