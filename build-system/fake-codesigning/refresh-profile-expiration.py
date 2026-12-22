#!/usr/bin/env python3
"""Re-issue the fake provisioning profiles with a new ExpirationDate.

The profiles in ./profiles carry the expiration date of the original App Store profiles, and
rules_apple refuses a profile whose ExpirationDate is in the past
("provisioning profile ExpirationDate ... is in the past"). Nothing else in the profile is changed:
the plist is re-signed with the self-signed certificate from ./certs/SelfSigned.p12, which is
already the developer certificate listed inside every profile.

Needs only openssl (works on Linux and macOS):

    python3 build-system/fake-codesigning/refresh-profile-expiration.py [--until 2036-12-31]
"""
import argparse
import datetime
import os
import plistlib
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def run(arguments, **kwargs):
    return subprocess.run(arguments, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kwargs).stdout


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--until', default='2036-12-31', help='new ExpirationDate (YYYY-MM-DD)')
    parser.add_argument('--p12-password', default='')
    args = parser.parse_args()

    expiration = datetime.datetime.strptime(args.until, '%Y-%m-%d')
    p12_path = os.path.join(HERE, 'certs', 'SelfSigned.p12')
    profiles_path = os.path.join(HERE, 'profiles')

    with tempfile.TemporaryDirectory() as temp:
        cert_path = os.path.join(temp, 'cert.pem')
        key_path = os.path.join(temp, 'key.pem')
        pass_in = 'pass:' + args.p12_password
        with open(cert_path, 'wb') as f:
            f.write(run(['openssl', 'pkcs12', '-in', p12_path, '-passin', pass_in, '-nokeys', '-clcerts', '-legacy']))
        with open(key_path, 'wb') as f:
            f.write(run(['openssl', 'pkcs12', '-in', p12_path, '-passin', pass_in, '-nocerts', '-nodes', '-legacy']))

        for name in sorted(os.listdir(profiles_path)):
            if not name.endswith('.mobileprovision'):
                continue
            path = os.path.join(profiles_path, name)
            content = run(['openssl', 'smime', '-inform', 'der', '-verify', '-noverify', '-in', path])
            profile = plistlib.loads(content)
            previous = profile['ExpirationDate']
            profile['ExpirationDate'] = expiration
            plist_path = os.path.join(temp, name + '.plist')
            with open(plist_path, 'wb') as f:
                f.write(plistlib.dumps(profile, fmt=plistlib.FMT_XML))
            signed = run([
                'openssl', 'smime', '-sign', '-binary', '-nodetach', '-md', 'sha256',
                '-signer', cert_path, '-inkey', key_path, '-in', plist_path, '-outform', 'der'
            ])
            with open(path, 'wb') as f:
                f.write(signed)
            print('{}: {} -> {}'.format(name, previous, expiration))


if __name__ == '__main__':
    sys.exit(main())
