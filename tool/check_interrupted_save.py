#!/usr/bin/env python3
"""Owned fixture: TERM just before/after rename, reopen, retry without duplication."""
import json
import selectors
import subprocess
import sys
import time
from pathlib import Path

repo = Path(__file__).resolve().parent.parent
folder = Path(sys.argv[1]).resolve()
assert folder.is_relative_to(repo / '.qa') and not folder.exists(), 'Fresh owned fixture path required'
dart = '/Users/nishiyama/Development/flutter/bin/cache/dart-sdk/bin/dart'
base = [dart, '--packages=.dart_tool/package_config.json', 'tool/restart_probe.dart']


def run(mode, fixture):
    process = subprocess.Popen(base + [mode, str(fixture)], cwd=repo / 'flutter_app',
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        stdout, stderr = process.communicate(timeout=30)
    except subprocess.TimeoutExpired:
        process.terminate()
        try:
            process.communicate(timeout=8)
        except subprocess.TimeoutExpired:
            raise RuntimeError('Owned probe resisted TERM; retained for diagnosis')
        raise RuntimeError('Owned probe exceeded bounded runtime')
    if process.returncode != 0:
        raise RuntimeError('Probe failed: ' + stderr[:2000])
    rows = [json.loads(line) for line in stdout.splitlines() if line.startswith('{')]
    assert rows and rows[-1].get('verified') is True
    return rows[-1]


def interrupt(mode, boundary, fixture):
    child = subprocess.Popen(base + [mode, str(fixture)], cwd=repo / 'flutter_app',
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    selector = selectors.DefaultSelector()
    try:
        selector.register(child.stdout, selectors.EVENT_READ)
        deadline = time.monotonic() + 25
        checkpoint = None
        while time.monotonic() < deadline:
            if selector.select(timeout=min(1, max(0, deadline - time.monotonic()))):
                line = child.stdout.readline()
                if not line:
                    break
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                if row.get('checkpoint') == boundary:
                    checkpoint = row
                    break
        assert checkpoint and checkpoint['pid'] == child.pid, 'Owned writer checkpoint missing'
        child.terminate()  # TERM only; never stop another task or escalate to kill -9.
        child.communicate(timeout=8)
        assert child.returncode != 0, 'Writer ended without interruption'
        return {'pid': child.pid, 'boundary': boundary, 'returncode': child.returncode, 'signalSent': 'TERM'}
    finally:
        selector.close()
        if child.poll() is None:
            child.terminate()
            try:
                child.communicate(timeout=8)
            except subprocess.TimeoutExpired:
                raise RuntimeError('Owned child resisted TERM; retained for diagnosis')


results = []
for published in (False, True):
    fixture = folder / ('after-rename' if published else 'before-rename')
    seed = run('seed', fixture)
    interrupted = interrupt('interruptPublished' if published else 'interrupt',
                            fixture.name, fixture)
    reopened = run('reopenPublished' if published else 'reopen', fixture)
    retried = run('retryPublished' if published else 'retry', fixture)
    final = run('reopenRetry', fixture)
    assert reopened['revision'] == seed['revision'] + int(published)
    assert retried['revision'] == seed['revision'] + 1 == final['revision']
    results.append({'seed': seed, 'interrupted': interrupted, 'reopened': reopened,
                    'retried': retried, 'final': final, 'singleEntryPreserved': True})
output = folder.parent / (folder.name + '-report.json')
output.write_text(json.dumps(results, indent=2))
print(json.dumps(results))
