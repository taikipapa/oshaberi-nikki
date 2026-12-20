"""Provision one local credential. Never prints it or replaces an existing item."""
import base64
import ctypes as c
import hashlib
import os
from pathlib import Path
import sys

P = c.c_void_p
cf = c.CDLL('/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation')
sec = c.CDLL('/System/Library/Frameworks/Security.framework/Security')


def call(lib, name, result, *types):
    f = getattr(lib, name)
    f.restype, f.argtypes = result, types
    return f


def const(name):
    return P.in_dll(sec, 'kSec' + name)


def string(value):
    return call(cf, 'CFStringCreateWithCString', P, P, c.c_char_p, c.c_uint32)(
        None, value.encode(), 0x08000100)


def provision():
    dest = Path(__file__).resolve().parents[1] / 'lib/services/diagnostic_digest.dart'
    if dest.exists():
        sys.exit('Digest already exists. No changes.')
    label = string('Oshaberi Nikki — Developer Diagnostics v1')
    access = P()
    # Empty trusted application list. Reading the login-keychain item requires
    # user approval, including for another invocation of this interpreter.
    apps = call(cf, 'CFArrayCreate', P, P, P, c.c_long, P)(None, None, 0, None)
    status = call(sec, 'SecAccessCreate', c.c_int, P, P, P)(label, apps, c.byref(access))
    if status:
        sys.exit(f'Keychain ACL status {status}')
    password = base64.urlsafe_b64encode(os.urandom(48))
    assert len(password) == 64
    data = call(cf, 'CFDataCreate', P, P, c.c_char_p, c.c_long)(None, password, 64)
    attrs = {
        'Class': const('ClassGenericPassword'),
        'AttrService': string('com.daitaina.oshaberi.developer-diagnostics.v1'),
        'AttrAccount': string('developer'),
        'AttrLabel': label,
        'AttrAccess': access,
        'ValueData': data,
    }
    array = P * len(attrs)
    query = call(cf, 'CFDictionaryCreate', P, P, P, P, c.c_long, P, P)(
        None, array(*(const(k) for k in attrs)), array(*attrs.values()), len(attrs), None, None)
    status = call(sec, 'SecItemAdd', c.c_int, P, P)(query, None)
    if status:
        sys.exit(f'Keychain add status {status}. No replacement attempted.')
    with dest.open('x') as out:
        out.write("const diagnosticDigest =\n    '" + hashlib.sha256(password).hexdigest() + "';\n")
    print('Keychain item added. Wrote SHA-256 digest only.')


if __name__ == '__main__':
    provision()
