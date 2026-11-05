#!/usr/bin/env python3
"""Tests for result coverage, normalization and comparisons; no matplotlib needed."""

import copy
import unittest

import RunUtf8Benchmark as bench


def records():
    result = [{'kind': 'config', 'samples': 3, 'bytes': 100}]
    result += [{
        'kind': 'corpus',
        'workload': workload,
        'bytes': 100,
        'scalars': 50,
        'errors': 0 if workload in bench.WORKLOADS[:5] else 10
    } for workload in bench.WORKLOADS]
    for workload, implementation, consumer in sorted(bench.expected_keys()):
        for round_number in range(3):
            result.append({
                'kind': 'sample',
                'workload': workload,
                'implementation': implementation,
                'consumer': consumer,
                'round': round_number,
                'passes': 2,
                'elapsed_ns': 400 if implementation.endswith('_valid') else 200,
                'result': 17,
            })
    return result


class BenchmarkTests(unittest.TestCase):

    def test_variants(self):
        data = records()
        variant = 'explicit_valid_combined'
        data[0]['implementations'] = bench.IMPLEMENTATIONS + [variant]
        for row in list(data):
            if row['kind'] == 'sample' and row['implementation'] == 'explicit_valid':
                data.append(dict(row, implementation=variant, elapsed_ns=row['elapsed_ns'] // 2))
        summary = bench.summarize(data)
        self.assertEqual(len(summary), 129)
        comparisons = bench.comparisons(data, summary)
        self.assertEqual(len(comparisons['optimization']), 33)
        self.assertEqual(len(comparisons['best_vs_best']), 48)
        self.assertEqual(len(comparisons['best_validation']), 30)
        for row in comparisons['optimization']:
            self.assertEqual(row['paired_speedup'], 2)
            self.assertEqual(row['paired_speedup_ci95'], [2, 2])
        for row in comparisons['best']:
            if row['family_contract'] == 'explicit_valid':
                self.assertEqual(row['implementation'], variant)
                self.assertEqual(row['speedup'], 2)
        for row in comparisons['best_validation']:
            if row['family'] == 'explicit':
                self.assertEqual(row['checking_overhead_percent'], 0)

    def test_variant_contracts(self):
        names = bench.IMPLEMENTATIONS + ['explicit_novalid_shift', 'machine_valid_direct']
        keys = bench.expected_keys(names)
        self.assertEqual(len(keys), 144)
        self.assertNotIn(('binary', 'explicit_novalid_shift', 'sum'), keys)
        for names in (bench.IMPLEMENTATIONS + ['unknown'], bench.IMPLEMENTATIONS * 2, []):
            with self.assertRaises(ValueError):
                bench.configured_implementations({'implementations': names})

    def test_coverage_and_normalization(self):
        summary = bench.summarize(records())
        self.assertEqual(len(summary), 96)
        for row in summary:
            checked = row['implementation'].endswith('_valid')
            self.assertEqual(row['median_ns_per_byte'], 2 if checked else 1)
            if row['workload'] in bench.WORKLOADS[:5]:
                self.assertEqual(row['median_ns_per_scalar'], 4 if checked else 2)
            else:
                self.assertIsNone(row['median_ns_per_scalar'])

    def test_overhead_denominators(self):
        data = records()
        comparisons = bench.comparisons(data, bench.summarize(data))
        self.assertEqual(len(comparisons['validation']), 30)
        self.assertEqual(len(comparisons['mismatch']), 96)
        for row in comparisons['validation']:
            self.assertEqual(row['checking_overhead_percent'], 100)
            self.assertEqual(row['trust_saving_percent'], 50)
            self.assertEqual(row['paired_ratio_ci95'], [2, 2])

    def test_reject_missing_duplicate_and_unsafe_cases(self):
        original = records()
        for data in (original[:-1], original + [original[-1]]):
            with self.assertRaises(ValueError):
                bench.summarize(data)
        unsafe = copy.deepcopy(original)
        unsafe.append({
            'kind': 'sample',
            'workload': 'binary',
            'implementation': 'explicit_novalid',
            'consumer': 'sum',
            'round': 0,
            'passes': 1,
            'elapsed_ns': 100,
            'result': 0,
        })
        with self.assertRaises(ValueError):
            bench.summarize(unsafe)

    def test_reject_bad_timings_results_and_corpora(self):
        for field, value in [('passes', 0), ('elapsed_ns', 0), ('result', 18), ('round', 99)]:
            data = records()
            data[-1][field] = value
            with self.assertRaises(ValueError):
                bench.summarize(data)
        data = records()
        data[1]['errors'] = 1
        with self.assertRaises(ValueError):
            bench.summarize(data)

    def test_percentiles(self):
        self.assertEqual(bench.percentile([4, 1, 2, 3], 0.5), 2.5)
        self.assertEqual(bench.median_interval([7, 7, 7]), [7, 7])


if __name__ == '__main__':
    unittest.main()
