"""Verify the disposable Seed APK's synthetic data only. No device access."""
import hashlib
import json
import sys
from pathlib import Path


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


raw = json.loads(Path(sys.argv[1]).read_text())
day = sys.argv[2]
payload = raw['payload']
require(hashlib.sha256(payload.encode()).hexdigest() == raw['sha256'], 'bad payload')
state = json.loads(payload)
entries = state['entries']
require(state['migration']['entryCount'] == len(entries) == 2, 'count mismatch')
for date, score, text in [(day, 83, '旧版からの引き継ぎ確認🌸'), ('2026-01-02', 0, '')]:
    entry = entries[date]
    require(entry['targetDate'] == date and entry['score'] == score and
            entry['content'] == text and entry['id'] == f'diary_{date}_aabbccd' and
            entry['createdAt'] == entry['updatedAt'] == date + 'T04:00:00.000Z',
            'entry mismatch')
    require('characterId' not in entry and 'characterComment' not in entry,
            'reaction leaked into migrated diary')
require(state['migration']['recoveredUnindexedCount'] == int(sys.argv[3]),
        'unexpected unindexed count')
print('PASS payload, 2 entries, dates, IDs, timestamps, 83/text, 0/empty, recovered count')
