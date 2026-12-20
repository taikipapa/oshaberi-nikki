"""Check the exact production build input, without logging client values."""
import hashlib
import json
from pathlib import Path
import sys


def validate(path):
    values = json.loads(Path(path).read_text())
    key = values.pop('OSHABERI_RC_ANDROID_PUBLIC_KEY', '')
    expected = {
        'OSHABERI_SALES_ENABLED': True,
        'OSHABERI_RC_SANDBOX': False,
        'OSHABERI_OWNER_STORE_TEST': False,
        'OSHABERI_PLAY_LICENSE_TESTER': False,
    }
    if values.keys() != expected.keys() or any(values[k] is not v for k, v in expected.items()):
        raise SystemExit('Invalid Play production flags')
    if hashlib.sha256(key.encode()).hexdigest() != (
        '772a8884ae1248bbb62c246d471eb7727735333a60b962ffb99e9e762313ec2d'
    ):
        raise SystemExit('Unexpected Play client')
    return key.encode()


if __name__ == '__main__':
    validate(sys.argv[1])
    print('Play production: sales ON, sandbox / owner test / Play tester OFF, client OK')
