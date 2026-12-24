"""Validate the Android AAB against the diary's signing and billing pins."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET
import zipfile
from verify_android_startup import verify_startup
from check_play_production import validate


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(*args):
    return subprocess.check_output(args, stderr=subprocess.STDOUT)


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('bundle', type=Path)
parser.add_argument('manifest', type=Path, help='bundletool dump manifest output')
parser.add_argument('config', type=Path, help='Private client definitions file')
mode = parser.add_mutually_exclusive_group(required=True)
mode.add_argument('--owner-test', action='store_true', help='Explicit test-only build, never promote')
mode.add_argument('--production', action='store_true',
                    help='Require normal Play sales and reject all owner-test UI')
mode.add_argument('--investigation', action='store_true',
                  help='Production settings plus open ad diagnostics, internal testing only')
args = parser.parse_args()
args.production = args.production or args.investigation
aab = args.bundle
root = Path(__file__).resolve().parents[1]
gradle = (root / 'android/app/build.gradle.kts').read_text()
version_code, = re.findall(r'^\s*versionCode\s*=\s*(\d+)\s*$', gradle, re.M)
version_name, = re.findall(r'^version:\s*([0-9.]+)\+\d+$', (root / 'pubspec.yaml').read_text(), re.M)
manifest = ET.parse(args.manifest).getroot()
verify_startup(aab, manifest)
android = '{http://schemas.android.com/apk/res/android}'
require(manifest.get('package') == 'com.daitaina.oshaberinikki' and
        manifest.get(android + 'versionCode') == version_code and
        manifest.get(android + 'versionName') == version_name, 'Unexpected package or version')
require(manifest.find('application').get(android + 'debuggable', 'false') == 'false',
        'Debuggable release')
require(any(p.get(android + 'name') == 'com.android.vending.BILLING'
            for p in manifest.findall('uses-permission')), 'Missing Play Billing')
check = run('jarsigner', '-J-Duser.language=en', '-verify', str(aab))
require(b'jar verified.' in check and b'unsigned entries' not in check, 'Unsigned content')
cert = run('keytool', '-J-Duser.language=en', '-printcert', '-file',
           str(Path.home()/'.config/oshaberi-nikki/upload_cert.der'))
signer = run('keytool', '-J-Duser.language=en', '-printcert', '-jarfile', str(aab))
pin = b'337613c62efde4299c4c85a062b1e723bc4aa8cabb2a93edc81a241927aeb5a5'
for output in [cert, signer]:
    hashes = re.findall(rb'SHA256: ([0-9A-F:]+)', output)
    require(len(hashes) == 1 and hashes[0].replace(b':', b'').lower() == pin, 'Wrong signer')
if args.production:
    key = validate(args.config)
else:
    flags = json.loads(args.config.read_text())
    require(set(flags) == {'OSHABERI_RC_ANDROID_PUBLIC_KEY', 'OSHABERI_RC_IOS_PUBLIC_KEY',
                           'OSHABERI_RC_SANDBOX', 'OSHABERI_SALES_ENABLED'} and
            flags['OSHABERI_RC_SANDBOX'] is True and flags['OSHABERI_SALES_ENABLED'] is False,
            'Wrong sandbox configuration')
    key = flags['OSHABERI_RC_ANDROID_PUBLIC_KEY'].encode()
    require(hashlib.sha256(key).hexdigest() ==
            '772a8884ae1248bbb62c246d471eb7727735333a60b962ffb99e9e762313ec2d',
            'Wrong RevenueCat client')
with zipfile.ZipFile(aab) as z:
    libs = [n for n in z.namelist() if n.endswith('/libapp.so')]
    require(sorted(n.split('/')[-2] for n in libs) ==
            ['arm64-v8a', 'armeabi-v7a', 'x86_64'], 'Unexpected ABIs')
    for name in libs:
        binary = z.read(name)
        require(not any(m in binary for m in (b'premium-test-switch', b'premium-simulation-confirm',
                                              b'owner-store-status')), 'Legacy premium UI')
        require(key in binary and b'premium_monthly' in binary, 'Wrong Play product or client')
        markers = (b'owner-store-confirm', b'store-entitlement-status')
        require((b'investigation-build' in binary) == args.investigation,
                'Open diagnostics do not match the requested mode')
        if args.production:
            require(all(b'ca-app-pub-2833241675946579/' + unit in binary
                        for unit in (b'8906630640', b'9675384460', b'7068568270')),
                    'Missing Android production ad unit')
            require(not any(m in binary for m in markers), 'Owner-test UI in production')
            require(not any(text.encode('utf-16le') in binary for text in
                            ('ストアでテスト購入', 'ストアのテスト購入', 'ライセンステスター本人専用')),
                    'Test purchase prompt in production')
            require('購入する'.encode('utf-16le') in binary, 'Missing purchase UI')
        else:
            require(all(m in binary for m in markers), 'Missing owner-test UI')
    require(sum(n.endswith('.webp') and "/assets/characters/" in n for n in z.namelist()) == 410,
            'Missing portraits')
print(f'{version_name} ({version_code})  com.daitaina.oshaberinikki  Play Billing  upload signature OK')
print('Investigation only, never promote' if args.investigation else 'Play production' if args.production else 'Owner test', '3 ABIs, checkout, client, 410 portraits OK')
print('SHA256', hashlib.sha256(aab.read_bytes()).hexdigest())
