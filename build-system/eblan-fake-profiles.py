#!/usr/bin/env python3
"""Generate fake (self-signed) provisioning profiles for Telegram, Share and NotificationService
for an arbitrary bundle id, based on build-system/fake-codesigning. The resulting IPA is only
meant to be re-signed elsewhere; nothing here is a real Apple profile."""
import datetime, os, plistlib, subprocess, sys, tempfile

src_dir, out_dir, team_id, bundle_id = sys.argv[1:5]
p12 = os.path.join(src_dir, 'certs', 'SelfSigned.p12')
os.makedirs(out_dir, exist_ok=True)

def load(path):
    data = subprocess.run(['openssl', 'smime', '-inform', 'der', '-verify', '-noverify', '-in', path],
                          check=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout
    return plistlib.loads(data)

tmp = tempfile.mkdtemp()
key = os.path.join(tmp, 'key.pem'); crt = os.path.join(tmp, 'crt.pem')
def pkcs12(extra, out):
    # OpenSSL 3 needs -legacy for the old RC2 p12; macOS' LibreSSL has no such flag.
    for legacy in (['-legacy'], []):
        r = subprocess.run(['openssl', 'pkcs12', '-in', p12, '-nodes'] + extra + ['-passin', 'pass:', '-out', out] + legacy,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if r.returncode == 0:
            return
    raise SystemExit('cannot read ' + p12)

pkcs12(['-nokeys'], crt)
pkcs12(['-nocerts'], key)

targets = {'Telegram': '', 'Share': '.Share', 'NotificationService': '.NotificationService'}
group = 'group.' + bundle_id
for name, suffix in targets.items():
    prof = load(os.path.join(src_dir, 'profiles', name + '.mobileprovision'))
    app_id = team_id + '.' + bundle_id + suffix
    ent = {
        'application-identifier': app_id,
        'com.apple.developer.team-identifier': team_id,
        'com.apple.security.application-groups': [group],
        'get-task-allow': True,
        'keychain-access-groups': [team_id + '.*'],
    }
    prof['Entitlements'] = ent
    # the stock fake profiles have expired; rules_apple refuses expired profiles
    prof['CreationDate'] = datetime.datetime(2026, 1, 1)
    prof['ExpirationDate'] = datetime.datetime(2046, 1, 1)
    prof['Name'] = 'EblanGramm ' + name
    prof['AppIDName'] = 'EblanGramm ' + name
    prof['TeamIdentifier'] = [team_id]
    prof['ApplicationIdentifierPrefix'] = [team_id]
    plist_path = os.path.join(tmp, name + '.plist')
    with open(plist_path, 'wb') as f:
        plistlib.dump(prof, f, fmt=plistlib.FMT_XML)
    out = os.path.join(out_dir, name + '.mobileprovision')
    subprocess.run(['openssl', 'smime', '-sign', '-inform', 'pem', '-in', plist_path, '-signer', crt,
                    '-inkey', key, '-outform', 'der', '-nodetach', '-binary', '-out', out], check=True)
    print('wrote', out, app_id)
