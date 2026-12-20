"""Check iOS premium mode independently in Flutter flags and the compiled app."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import zipfile

BUNDLE = 'com.daitaina.oshaberi-nikki'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def check_config(path, store, appstore=False):
    settings = dict(line.split('=', 1) for line in path.read_text().splitlines()
                    if '=' in line and not line.startswith('//'))
    flags = {}
    for item in settings['DART_DEFINES'].split(','):
        key, value = base64.b64decode(item, validate=True).decode().split('=', 1)
        if key.startswith('OSHABERI_'):
            require(key not in flags, 'Repeated application define')
            flags[key] = value
    if appstore:
        key = flags.pop('OSHABERI_RC_IOS_PUBLIC_KEY', '')
        require(hashlib.sha256(key.encode()).hexdigest() ==
                '69bb9539d72e0b10a09604625b2d2a714f3ee91a2a0781bbbdfa18f1e74a8aa0',
                'Wrong iOS client')
        require(flags == {'OSHABERI_SALES_ENABLED': 'true'}, 'Wrong App Store mode')
    elif store:
        for platform, digest in [
            ('IOS', '69bb9539d72e0b10a09604625b2d2a714f3ee91a2a0781bbbdfa18f1e74a8aa0'),
            ('ANDROID', '772a8884ae1248bbb62c246d471eb7727735333a60b962ffb99e9e762313ec2d'),
        ]:
            value = flags.pop('OSHABERI_RC_' + platform + '_PUBLIC_KEY', '')
            require(hashlib.sha256(value.encode()).hexdigest() == digest, 'Wrong public client')
        require(flags == {'OSHABERI_OWNER_STORE_TEST': 'true', 'OSHABERI_RC_SANDBOX': 'true',
                          'OSHABERI_SALES_ENABLED': 'false'}, 'Wrong owner store test mode')
    else:
        require(not flags, 'Unexpected simulation, store or Sandbox defines')
    require(settings.get('TRACK_WIDGET_CREATION') == 'false' and
            settings.get('FLUTTER_TARGET') == 'lib/main.dart', 'Unexpected Flutter configuration')
    return settings


def check_app(info, settings):
    require(info['CFBundleIdentifier'] == BUNDLE and
            info['CFBundleShortVersionString'] == settings['FLUTTER_BUILD_NAME'] and
            str(info['CFBundleVersion']) == settings['FLUTTER_BUILD_NUMBER'],
            'Wrong application or version')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['public', 'store', 'appstore'])
    parser.add_argument('--config', type=Path, default=Path('ios/Flutter/Generated.xcconfig'))
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--aot', type=Path)
    source.add_argument('--archive', type=Path)
    source.add_argument('--ipa', type=Path)
    args = parser.parse_args()
    store = args.mode == 'store'
    appstore = args.mode == 'appstore'
    settings = check_config(args.config, store, appstore)
    binary = 'Frameworks/App.framework/App'
    result = dict(mode=args.mode, version=settings['FLUTTER_BUILD_NAME'],
                  build=settings['FLUTTER_BUILD_NUMBER'], sales=appstore, sandbox=store)
    if args.ipa:
        with zipfile.ZipFile(args.ipa) as ipa:
            prefix = 'Payload/Runner.app/'
            info = plistlib.loads(ipa.read(prefix + 'Info.plist'))
            check_app(info, settings)
            require(info.get('TFInternalTestingOnly', False) is store, 'Incorrect IPA distribution')
            result['internalOnly'] = store
            data = ipa.read(prefix + binary)
    elif args.archive:
        app = args.archive / 'Products/Applications/Runner.app'
        info = plistlib.loads((app / 'Info.plist').read_bytes())
        check_app(info, settings)
        require(not appstore or not info.get('TFInternalTestingOnly'), 'Internal archive')
        data = (app / binary).read_bytes()
    else:
        data = args.aot.read_bytes()
    # Xcode can wrap a single arm64 slice in a universal framework.
    arm = data
    if data[:4] == bytes.fromhex('cafebabe'):
        _, count, cpu, _, offset, size, _ = struct.unpack_from('>7I', data)
        require(count == 1 and cpu == 0x0100000c and offset + size <= len(data),
                'Expected a single arm64 slice')
        arm = data[offset:offset + size]
    require(arm[:8] == struct.pack('<II', 0xfeedfacf, 0x0100000c),
            'Expected iOS arm64 Mach-O')
    for marker, expected in [('premium-test-switch', False),
                             ('premium-simulation-confirm', False), ('owner-store-status', False),
                             ('owner-store-confirm', store), ('store-entitlement-status', store)]:
        present = marker.encode() in arm
        require(present == expected, 'Unexpected AOT marker: ' + marker)
        result[marker] = present
    if appstore:
        for marker in (b'diaryStoreEnvironment', b'diarySandboxEntitlement'):
            require(marker in arm, 'Missing Apple distribution check')
    result['aotSha256'] = hashlib.sha256(data).hexdigest()
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
