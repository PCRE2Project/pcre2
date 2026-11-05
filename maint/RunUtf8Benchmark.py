#!/usr/bin/env python3
"""Compile, verify, measure and plot the standalone UTF-8 benchmark.

Requires Python 3.10+ and matplotlib (only for plotting):
  python3 -m venv build-utf8-bench/venv
  build-utf8-bench/venv/bin/pip install matplotlib
  build-utf8-bench/venv/bin/python maint/RunUtf8Benchmark.py

Use --cc gcc-14 clang-19 to select versioned compilers. The C executable emits
JSON Lines; results.json preserves every record plus metadata and derived
statistics. --plot-only results.json regenerates figures without benchmarking.
No validate-then-consume reuse ratio is assumed.
--variants measures optimization candidates and baselines in the same binary.
"""

import argparse
from collections import defaultdict
import csv
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import random
import shlex
import shutil
import statistics
import subprocess
import sys

WORKLOADS = [
    'ascii',
    'two',
    'three',
    'four',
    'mixed',
    'ascii_noise',
    'two_noise',
    'three_noise',
    'four_noise',
    'mixed_noise',
    'binary',
]
IMPLEMENTATIONS = ['explicit_novalid', 'explicit_valid', 'machine_novalid', 'machine_valid']
CONSUMERS = ['sum', 'count', 'call']
COLORS = ['#0072B2', '#56B4E9', '#D55E00', '#E69F00']


def positive(value):
    number = int(value, 0)
    if number <= 0:
        raise argparse.ArgumentTypeError('must be a positive integer')
    return number


def percentile(values, fraction):
    ordered = sorted(values)
    index = (len(ordered) - 1) * fraction
    lower = int(index)
    upper = min(lower + 1, len(ordered) - 1)
    return ordered[lower] + (ordered[upper] - ordered[lower]) * (index - lower)


def median_interval(values):
    """Deterministic percentile bootstrap; samples, not individual passes."""
    rng = random.Random(1729)
    medians = [statistics.median(rng.choices(values, k=len(values))) for _ in range(2000)]
    return [percentile(medians, 0.025), percentile(medians, 0.975)]


def base_implementation(name):
    matches = [base for base in IMPLEMENTATIONS if name == base or name.startswith(base + '_')]
    if len(matches) != 1:
        raise ValueError(f'unknown implementation family: {name}')
    return matches[0]


def configured_implementations(config):
    names = config.get('implementations', IMPLEMENTATIONS)
    if not isinstance(names, list) or not all(isinstance(name, str) for name in names):
        raise ValueError('implementations must be a list of names')
    if len(names) != len(set(names)) or not set(IMPLEMENTATIONS).issubset(names):
        raise ValueError('duplicate implementations or missing baselines')
    for name in names:
        base_implementation(name)
    return names


def expected_keys(names=None):
    names = IMPLEMENTATIONS if names is None else names
    return {(workload, implementation, consumer)
            for workload in WORKLOADS
            for implementation in names
            for consumer in CONSUMERS
            if workload in WORKLOADS[:5] or not base_implementation(implementation).endswith('_novalid')}


def summarize(records):
    configs = [r for r in records if r['kind'] == 'config']
    corpora_list = [r for r in records if r['kind'] == 'corpus']
    if len(configs) != 1:
        raise ValueError('expected exactly one configuration record')
    if len(corpora_list) != 11 or {r['workload'] for r in corpora_list} != set(WORKLOADS):
        raise ValueError('expected all eleven unique corpora')
    config = configs[0]
    corpora = {r['workload']: r for r in corpora_list}
    groups = defaultdict(list)
    for record in records:
        if record['kind'] == 'sample':
            key = (record['workload'], record['implementation'], record['consumer'])
            if record['passes'] <= 0 or record['elapsed_ns'] <= 0:
                raise ValueError('non-positive timing/pass count')
            groups[key].append(record)
        elif record['kind'] not in ('config', 'corpus'):
            raise ValueError(f"unknown record kind: {record['kind']}")
    if set(groups) != expected_keys(configured_implementations(config)):
        raise ValueError('timings do not cover exactly the configured eligible cases')
    results = []
    for key, samples in sorted(groups.items()):
        if (len(samples) != config['samples'] or {r['round'] for r in samples} != set(range(config['samples']))):
            raise ValueError(f'missing or duplicate rounds: {key}')
        if len({r['result'] for r in samples}) != 1:
            raise ValueError(f'inconsistent consumer result: {key}')
        workload, implementation, consumer = key
        corpus = corpora[workload]
        if corpus['bytes'] <= 0 or corpus['bytes'] > config['bytes']:
            raise ValueError('invalid corpus byte count')
        if workload in WORKLOADS[:5] and corpus['errors'] != 0:
            raise ValueError('valid corpus contains errors')
        per_pass = [r['elapsed_ns'] / r['passes'] for r in samples]
        per_byte = [time / corpus['bytes'] for time in per_pass]
        median = statistics.median(per_byte)
        results.append({
            'workload':
            workload,
            'implementation':
            implementation,
            'consumer':
            consumer,
            'median_ns_per_byte':
            median,
            'mean_ns_per_byte':
            statistics.mean(per_byte),
            'min_ns_per_byte':
            min(per_byte),
            'max_ns_per_byte':
            max(per_byte),
            'p10_ns_per_byte':
            percentile(per_byte, 0.1),
            'p90_ns_per_byte':
            percentile(per_byte, 0.9),
            'median_ci95_ns_per_byte':
            median_interval(per_byte),
            'median_ns_per_scalar':
            (statistics.median(per_pass) / corpus['scalars'] if corpus['errors'] == 0 and corpus['scalars'] else None),
            'median_ns_per_event':
            statistics.median(per_pass) / (corpus['scalars'] + corpus['errors']),
            'gib_per_second':
            1e9 / median / (1024**3),
        })
    return results


def comparisons(records, summaries):
    groups = defaultdict(dict)
    for record in records:
        if record['kind'] == 'sample':
            key = (record['workload'], record['implementation'], record['consumer'])
            groups[key][record['round']] = record['elapsed_ns'] / record['passes']
    checking = []
    for workload in WORKLOADS[:5]:
        for consumer in CONSUMERS:
            for family in ('explicit', 'machine'):
                checked = groups[(workload, family + '_valid', consumer)]
                trusted = groups[(workload, family + '_novalid', consumer)]
                ratios = [checked[r] / trusted[r] for r in sorted(checked)]
                ratio = statistics.median(ratios)
                checking.append({
                    'workload': workload,
                    'consumer': consumer,
                    'family': family,
                    'paired_median_checked_over_trusted': ratio,
                    'paired_ratio_ci95': median_interval(ratios),
                    'checking_overhead_percent': 100 * (ratio - 1),
                    'trust_saving_percent': 100 * (1 - 1 / ratio),
                })
    mismatch = []
    for workload in WORKLOADS:
        for consumer in CONSUMERS:
            for contract, names in (
                ('checked', ['explicit_valid', 'machine_valid']),
                ('trusted', ['explicit_novalid', 'machine_novalid']),
            ):
                rows = [
                    r for r in summaries
                    if r['workload'] == workload and r['consumer'] == consumer and r['implementation'] in names
                ]
                if not rows:
                    continue
                best = min(rows, key=lambda r: r['median_ns_per_byte'])
                for row in rows:
                    mismatch.append({
                        'workload': workload,
                        'consumer': consumer,
                        'contract': contract,
                        'implementation': row['implementation'],
                        'best_implementation': best['implementation'],
                        'factor': row['median_ns_per_byte'] / best['median_ns_per_byte'],
                    })
    optimization = []
    for (workload, implementation, consumer), times in sorted(groups.items()):
        base = base_implementation(implementation)
        if implementation == base:
            continue
        ratios = [groups[(workload, base, consumer)][r] / times[r] for r in sorted(times)]
        optimization.append({
            'workload': workload,
            'consumer': consumer,
            'implementation': implementation,
            'baseline': base,
            'paired_speedup': statistics.median(ratios),
            'paired_speedup_ci95': median_interval(ratios),
        })
    best = []
    for workload in WORKLOADS:
        for consumer in CONSUMERS:
            for base in IMPLEMENTATIONS:
                eligible = [
                    r for r in summaries if r['workload'] == workload and r['consumer'] == consumer
                    and base_implementation(r['implementation']) == base
                ]
                if not eligible:
                    continue
                row = min(eligible, key=lambda r: r['median_ns_per_byte'])
                baseline = next(r for r in eligible if r['implementation'] == base)
                best.append({
                    'workload': workload,
                    'consumer': consumer,
                    'family_contract': base,
                    'implementation': row['implementation'],
                    'median_ns_per_byte': row['median_ns_per_byte'],
                    'baseline_ns_per_byte': baseline['median_ns_per_byte'],
                    'speedup': baseline['median_ns_per_byte'] / row['median_ns_per_byte'],
                })
    best_validation = []
    best_vs_best = []
    lookup = {(r['workload'], r['consumer'], r['family_contract']): r for r in best}
    for workload in WORKLOADS:
        for consumer in CONSUMERS:
            for suffix in ('valid', 'novalid'):
                explicit = lookup.get((workload, consumer, 'explicit_' + suffix))
                machine = lookup.get((workload, consumer, 'machine_' + suffix))
                if explicit is None:
                    continue
                best_vs_best.append({
                    'workload':
                    workload,
                    'consumer':
                    consumer,
                    'contract':
                    suffix,
                    'explicit_variant':
                    explicit['implementation'],
                    'machine_variant':
                    machine['implementation'],
                    'explicit_ns_per_byte':
                    explicit['median_ns_per_byte'],
                    'machine_ns_per_byte':
                    machine['median_ns_per_byte'],
                    'explicit_over_machine':
                    explicit['median_ns_per_byte'] / machine['median_ns_per_byte'],
                })
            if workload not in WORKLOADS[:5]:
                continue
            for family in ('explicit', 'machine'):
                checked = lookup[(workload, consumer, family + '_valid')]
                trusted = lookup[(workload, consumer, family + '_novalid')]
                ratio = checked['median_ns_per_byte'] / trusted['median_ns_per_byte']
                best_validation.append({
                    'workload': workload,
                    'consumer': consumer,
                    'family': family,
                    'checked_variant': checked['implementation'],
                    'trusted_variant': trusted['implementation'],
                    'checking_overhead_percent': 100 * (ratio - 1),
                    'trust_saving_percent': 100 * (1 - 1 / ratio),
                })
    return {
        'validation': checking,
        'mismatch': mismatch,
        'optimization': optimization,
        'best': best,
        'best_validation': best_validation,
        'best_vs_best': best_vs_best
    }


def plot_optimization(document, output):
    import matplotlib.pyplot as plt

    for build in document['builds']:
        if not build['comparisons'].get('optimization'):
            continue
        names = configured_implementations(next(r for r in build['records'] if r['kind'] == 'config'))
        fig, axes = plt.subplots(4, 3, figsize=(20, 14), layout='constrained')
        for row, base in zip(axes, IMPLEMENTATIONS):
            variants = [name for name in names if base_implementation(name) == base]
            for ax, consumer in zip(row, CONSUMERS):
                selected_workloads = WORKLOADS[:5] if base.endswith('_novalid') else WORKLOADS
                for name in variants:
                    lookup = {
                        r['workload']: r
                        for r in build['summary'] if r['implementation'] == name and r['consumer'] == consumer
                    }
                    ax.plot(selected_workloads, [lookup[w]['median_ns_per_byte'] for w in selected_workloads],
                            marker='o',
                            label='baseline' if name == base else name[len(base) + 1:])
                ax.set_title(base + ' / ' + consumer)
                ax.set_ylabel('ns / byte')
                ax.tick_params(axis='x', rotation=45, labelsize=8)
                ax.grid(alpha=0.2)
                ax.legend(fontsize=8)
        fig.suptitle(build['label'] + ': all candidates, including regressions')
        fig.savefig(output / (build['label'] + '-candidates.png'), dpi=150)
        plt.close(fig)

    builds = [b for b in document['builds'] if b['comparisons'].get('optimization')]
    if not builds:
        return
    fig, axes = plt.subplots(len(builds), 2, figsize=(18, 2.8 * len(builds)), squeeze=False, layout='constrained')
    for row, build in zip(axes, builds):
        lookup = {
            (r['workload'], r['consumer'], r['family_contract']): r['median_ns_per_byte']
            for r in build['comparisons']['best']
        }
        for ax, suffix in zip(row, ('valid', 'novalid')):
            matrix = [[
                math.log2(lookup[(w, c, 'explicit_' + suffix)] / lookup[(w, c, 'machine_' + suffix)]) if
                (w, c, 'explicit_' + suffix) in lookup else math.nan for w in WORKLOADS
            ] for c in CONSUMERS]
            image = ax.imshow(matrix, cmap='coolwarm', vmin=-3, vmax=3, aspect='auto')
            ax.set_title(build['label'] + ' / ' + suffix)
            ax.set_xticks(range(11), WORKLOADS, rotation=35, ha='right', fontsize=8)
            ax.set_yticks(range(3), CONSUMERS)
            for y, values in enumerate(matrix):
                for x, value in enumerate(values):
                    ax.text(x,
                            y,
                            f'{2 ** value:.2f}x' if math.isfinite(value) else '-',
                            ha='center',
                            va='center',
                            fontsize=8)
    fig.colorbar(image, ax=list(axes.flat), label='log2(best explicit / best machine time)', shrink=0.6)
    fig.suptitle('Best measured variant per cell (includes baseline): <1 favors explicit; >1 favors DFA')
    fig.savefig(output / 'best-vs-best.png', dpi=150)
    plt.close(fig)
    fig, axes = plt.subplots(len(builds), 3, figsize=(16, 2.8 * len(builds)), squeeze=False, layout='constrained')
    for row, build in zip(axes, builds):
        for ax, consumer in zip(row, CONSUMERS):
            for family, offset, color in [('explicit', -0.18, COLORS[0]), ('machine', 0.18, COLORS[2])]:
                lookup = {
                    r['workload']: r
                    for r in build['comparisons']['best_validation']
                    if r['consumer'] == consumer and r['family'] == family
                }
                ax.bar([i + offset for i in range(5)], [lookup[w]['checking_overhead_percent'] for w in WORKLOADS[:5]],
                       width=0.35,
                       color=color,
                       label=family)
            ax.axhline(0, color='black', linewidth=0.6)
            ax.set_xticks(range(5), WORKLOADS[:5])
            ax.set_title(build['label'] + ' / ' + consumer)
            ax.set_ylabel('checking overhead (%)')
            ax.grid(axis='y', alpha=0.2)
    axes[0][0].legend()
    fig.suptitle('Best checked vs best trusted per family/cell; selected medians, not matched implementations')
    fig.savefig(output / 'best-validation-overhead.png', dpi=150)
    plt.close(fig)


def plot_results(document, output):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt

    output.mkdir(parents=True, exist_ok=True)
    for build in document['builds']:
        label = build['label']
        rows = build['summary']
        fig, axes = plt.subplots(3, 1, figsize=(15, 12), layout='constrained')
        for ax, consumer in zip(axes, CONSUMERS):
            for i, (implementation, color) in enumerate(zip(IMPLEMENTATIONS, COLORS)):
                points = {
                    r['workload']: r
                    for r in rows if r['consumer'] == consumer and r['implementation'] == implementation
                }
                positions = [j + (i - 1.5) * 0.2 for j, w in enumerate(WORKLOADS) if w in points]
                selected = [points[w] for w in WORKLOADS if w in points]
                values = [r['median_ns_per_byte'] for r in selected]
                errors = [
                    [v - r['median_ci95_ns_per_byte'][0] for v, r in zip(values, selected)],
                    [r['median_ci95_ns_per_byte'][1] - v for v, r in zip(values, selected)],
                ]
                ax.bar(positions, values, width=0.19, label=implementation, color=color, yerr=errors, capsize=2)
            ax.set_title(consumer +
                         (' (successful scalar count, not boolean validation)' if consumer == 'count' else ''))
            ax.set_ylabel('ns / input byte (lower is better)')
            ax.set_xticks(range(len(WORKLOADS)), WORKLOADS, rotation=25, ha='right')
            ax.grid(axis='y', alpha=0.2)
        axes[0].legend(ncols=4, fontsize=9)
        fig.suptitle(label + ': medians and bootstrap 95% intervals; unchecked skips noisy inputs')
        fig.savefig(output / f'{label}-throughput.png', dpi=150)
        plt.close(fig)

    fig, axes = plt.subplots(len(document['builds']),
                             3,
                             figsize=(15, 3 * len(document['builds'])),
                             squeeze=False,
                             layout='constrained')
    for axes_row, build in zip(axes, document['builds']):
        for ax, consumer in zip(axes_row, CONSUMERS):
            for family, offset, color in [('explicit', -0.18, COLORS[0]), ('machine', 0.18, COLORS[2])]:
                lookup = {
                    r['workload']: r
                    for r in build['comparisons']['validation'] if r['consumer'] == consumer and r['family'] == family
                }
                selected = [lookup[w] for w in WORKLOADS[:5]]
                values = [r['checking_overhead_percent'] for r in selected]
                errors = [
                    [v - 100 * (r['paired_ratio_ci95'][0] - 1) for v, r in zip(values, selected)],
                    [100 * (r['paired_ratio_ci95'][1] - 1) - v for v, r in zip(values, selected)],
                ]
                ax.bar([i + offset for i in range(5)],
                       values,
                       width=0.35,
                       color=color,
                       label=family,
                       yerr=errors,
                       capsize=2)
            ax.axhline(0, color='black', linewidth=0.6)
            ax.set_xticks(range(5), WORKLOADS[:5])
            ax.set_title(f"{build['label']} / {consumer}")
            ax.set_ylabel('checking overhead (%)')
            ax.grid(axis='y', alpha=0.2)
    axes[0][0].legend()
    fig.suptitle('Paired checked / trusted timings on identical valid inputs (not recovery cost)')
    fig.savefig(output / 'validation-overhead.png', dpi=150)
    plt.close(fig)

    fig, axes = plt.subplots(1, 3, figsize=(16, 5), layout='constrained')
    for ax, consumer in zip(axes, CONSUMERS):
        for build in document['builds']:
            rows = [r for r in build['summary'] if r['consumer'] == consumer and r['workload'] == 'mixed']
            values = {r['implementation']: r['median_ns_per_byte'] for r in rows}
            ax.plot(IMPLEMENTATIONS, [values[i] for i in IMPLEMENTATIONS], marker='o', label=build['label'])
        ax.set_title('mixed / ' + consumer)
        ax.set_ylabel('ns / input byte')
        ax.tick_params(axis='x', rotation=30)
        ax.grid(alpha=0.2)
    axes[0].legend(fontsize=8)
    fig.savefig(output / 'compiler-comparison.png', dpi=150)
    plt.close(fig)

    matrices = []
    for build in document['builds']:
        lookup = {
            (r['workload'], r['consumer'], r['implementation']): r['median_ns_per_byte']
            for r in build['summary']
        }
        for suffix in ('valid', 'novalid'):
            matrices.append([[
                math.log2(lookup[(w, c, 'explicit_' + suffix)] / lookup[(w, c, 'machine_' + suffix)]) if
                (w, c, 'explicit_' + suffix) in lookup else math.nan for w in WORKLOADS
            ] for c in CONSUMERS])
    limit = max(abs(v) for matrix in matrices for row in matrix for v in row if math.isfinite(v))
    fig, axes = plt.subplots(len(document['builds']),
                             2,
                             figsize=(18, 2.6 * len(document['builds'])),
                             squeeze=False,
                             layout='constrained')
    for i, (ax, matrix) in enumerate(zip(axes.flat, matrices)):
        image = ax.imshow(matrix, cmap='coolwarm', vmin=-max(limit, 0.01), vmax=max(limit, 0.01), aspect='auto')
        ax.set_title(document['builds'][i // 2]['label'] + (' / checked' if i % 2 == 0 else ' / trusted'))
        ax.set_xticks(range(11), WORKLOADS, rotation=35, ha='right', fontsize=8)
        ax.set_yticks(range(3), CONSUMERS)
        for y, row in enumerate(matrix):
            for x, value in enumerate(row):
                ax.text(x,
                        y,
                        f'{2 ** value:.2f}x' if math.isfinite(value) else '-',
                        ha='center',
                        va='center',
                        fontsize=8)
    fig.colorbar(image, ax=list(axes.flat), label='log2(explicit time / machine time)', shrink=0.6)
    fig.suptitle('Task matching: ratio < 1 favors explicit; ratio > 1 favors machine; - = not eligible')
    fig.savefig(output / 'task-matching.png', dpi=150)
    plt.close(fig)
    plot_optimization(document, output)


def save_results(document, output):
    temporary = output / 'results.json.tmp'
    temporary.write_text(json.dumps(document, indent=2) + '\n')
    temporary.replace(output / 'results.json')


def write_tables(document, output):
    for name in ('optimization', 'best', 'best_validation', 'best_vs_best'):
        rows = [
            dict(build=build['label'], **row) for build in document['builds']
            for row in build['comparisons'].get(name, [])
        ]
        if rows:
            with (output / (name + '.csv')).open('w', newline='') as stream:
                writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
                writer.writeheader()
                writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--cc', nargs='+', default=['gcc', 'clang'])
    parser.add_argument('--opt', nargs='+', choices=['O2', 'O3', 'Os'], default=['O2', 'O3', 'Os'])
    parser.add_argument('--cflags', default='', help='extra flags, e.g. --cflags=-march=native')
    parser.add_argument('--variants', action='store_true', help='measure optimization candidates alongside baselines')
    parser.add_argument('--bytes', type=positive, default=8 * 1024 * 1024)
    parser.add_argument('--samples', type=positive, default=15)
    parser.add_argument('--warmups', type=positive, default=2)
    parser.add_argument('--sample-ms', type=positive, default=50)
    parser.add_argument('--seed', type=lambda s: int(s, 0), default=0x123456789abcdef0)
    parser.add_argument('--cpu', type=int, help='logical CPU; defaults to first allowed CPU')
    parser.add_argument('--output', type=Path, default=Path('build-utf8-bench/results'))
    parser.add_argument('--plot-only', type=Path)
    args = parser.parse_args()
    if args.plot_only:
        document = json.loads(args.plot_only.read_text())
        plot_results(document, args.output)
        write_tables(document, args.output)
        return
    if args.bytes < 4 or args.sample_ms > 60000 or not 0 <= args.seed < 2**64:
        parser.error('need bytes >= 4, sample-ms <= 60000 and a uint64 seed')
    if len(set(args.cc)) != len(args.cc) or len(set(args.opt)) != len(args.opt):
        parser.error('duplicate compilers or optimization levels')
    if not hasattr(os, 'sched_getaffinity'):
        parser.error('CPU pinning requires Linux sched_getaffinity/sched_setaffinity')
    allowed = sorted(os.sched_getaffinity(0))
    cpu = allowed[0] if args.cpu is None else args.cpu
    if cpu not in allowed:
        parser.error(f'CPU {cpu} is not in allowed affinity {allowed}')
    # Fail before a long measurement if the plotting dependency is missing.
    import matplotlib

    source = Path(__file__).resolve().with_name('utf8-bench.c')
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    binary_dir = output / 'bin'
    binary_dir.mkdir(exist_ok=True)
    document = {
        'schema_version': 1,
        'complete': False,
        'expected_builds': len(args.cc) * len(args.opt),
        'started_utc': datetime.now(timezone.utc).isoformat(),
        'command': sys.argv,
        'source_sha256': hashlib.sha256(source.read_bytes()).hexdigest(),
        'runner_sha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        'environment': {
            'platform': platform.platform(),
            'python': sys.version,
            'matplotlib': matplotlib.__version__,
            'allowed_cpus': allowed,
            'selected_cpu': cpu,
            'lscpu': subprocess.check_output(['lscpu', '-J'], text=True),
        },
        'builds': [],
    }
    os.sched_setaffinity(0, {cpu})
    try:
        for compiler_index, compiler in enumerate(args.cc):
            executable = shutil.which(compiler)
            if executable is None:
                parser.error(f'compiler not found: {compiler}')
            version = subprocess.check_output([executable, '--version'], text=True).strip()
            for opt in args.opt:
                label = f'{compiler_index}-{Path(compiler).name}-{opt}'
                binary = binary_dir / label
                command = [
                    executable, '-std=c99', '-' + opt, '-Wall', '-Wextra', '-Werror', '-pedantic',
                    *(['-DUTF8_BENCH_VARIANTS'] if args.variants else []), *shlex.split(args.cflags),
                    str(source), '-o',
                    str(binary)
                ]
                print('+ ' + shlex.join(command), file=sys.stderr, flush=True)
                subprocess.run(command, check=True)
                self_test = json.loads(subprocess.check_output([str(binary), '--self-test'], text=True))
                if self_test.get('self_test') != 'passed':
                    raise ValueError('compiler self-test did not pass')
                run_command = [
                    str(binary), '--bytes',
                    str(args.bytes), '--samples',
                    str(args.samples), '--warmups',
                    str(args.warmups), '--sample-ms',
                    str(args.sample_ms), '--seed',
                    str(args.seed)
                ]
                print('+ ' + shlex.join(run_command), file=sys.stderr, flush=True)
                raw_path = output / (label + '.jsonl')
                with raw_path.open('w') as raw:
                    subprocess.run(run_command, stdout=raw, check=True)
                records = [json.loads(line) for line in raw_path.read_text().splitlines()]
                summary = summarize(records)
                corpora = [r for r in records if r['kind'] == 'corpus']
                if document['builds']:
                    previous = [r for r in document['builds'][0]['records'] if r['kind'] == 'corpus']
                    if corpora != previous:
                        raise ValueError('corpora differ between compiler builds')
                document['builds'].append({
                    'label': label,
                    'compiler': executable,
                    'version': version,
                    'compile_command': command,
                    'run_command': run_command,
                    'binary_sha256': hashlib.sha256(binary.read_bytes()).hexdigest(),
                    'self_test': self_test,
                    'records': records,
                    'summary': summary,
                    'comparisons': comparisons(records, summary),
                })
                save_results(document, output)
    finally:
        os.sched_setaffinity(0, allowed)
    document['complete'] = True
    document['completed_utc'] = datetime.now(timezone.utc).isoformat()
    save_results(document, output)
    plot_results(document, output)
    write_tables(document, output)
    print(f"Results: {output / 'results.json'}")


if __name__ == '__main__':
    main()
