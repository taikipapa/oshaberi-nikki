"""Check the physical Flutter asset bundle, including unlisted stale files."""
import hashlib
import json
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
bundle = Path(sys.argv[1])
manifest = json.loads((root / 'tool/flutter_portraits.json').read_text())
entries = {item['path']: item for group in manifest['characters'].values()
           for item in group.values()}
actual = {p.relative_to(bundle).as_posix() for p in
          (bundle / 'assets/characters').rglob('*') if p.is_file()}
if not entries or actual != set(entries) or not all(p.endswith('.webp') for p in actual):
    raise SystemExit(f'Unexpected: {actual - set(entries)}, missing: {set(entries) - actual}')
total = 0
for path, entry in entries.items():
    data = (bundle / path).read_bytes()
    if (data[:4] != b'RIFF' or data[8:12] != b'WEBP' or len(data) != entry['bytes']
            or hashlib.sha256(data).hexdigest() != entry['sha256']):
        raise SystemExit(f'Invalid bundled WebP: {path}')
    total += len(data)
print(f"assets/characters: {len(actual)} WebP, 0 PNG, {total} bytes, all hashes matched")
print("Flutter bundle bytes including engine assets and code:",
      sum(p.stat().st_size for p in bundle.rglob('*') if p.is_file()))
