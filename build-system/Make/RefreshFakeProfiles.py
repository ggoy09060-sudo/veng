"""Venggram: re-sign build-system/fake-codesigning's provisioning profiles with a fresh expiration date.

The fake profiles in the repository expire (rules_apple refuses a profile whose ExpirationDate is in the past), so CI
re-signs them with the repository's self-signed certificate before every build. The result is only good for producing
an .ipa that is re-signed with a real certificate afterwards.

Usage: python3 build-system/Make/RefreshFakeProfiles.py --path build-system/fake-codesigning
"""

import argparse
import datetime
import os
import shutil
import tempfile

from BuildEnvironment import run_executable_with_output
import GenerateProfiles


def refresh(fake_codesigning_path, years):
    certs_path = os.path.join(fake_codesigning_path, 'certs')
    profiles_path = os.path.join(fake_codesigning_path, 'profiles')
    p12_path = os.path.join(certs_path, 'SelfSigned.p12')

    certificate_data = GenerateProfiles.get_certificate_base64_from_p12(p12_path, '')
    signing_identity = GenerateProfiles.get_signing_identity_from_p12(p12_path, '')
    if not signing_identity:
        raise Exception('Could not read the signing identity from {}'.format(p12_path))
    print('RefreshFakeProfiles: signing identity {}'.format(signing_identity))

    now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
    creation = (now - datetime.timedelta(days=1)).strftime('%Y-%m-%dT%H:%M:%SZ')
    expiration = (now + datetime.timedelta(days=365 * years)).strftime('%Y-%m-%dT%H:%M:%SZ')

    keychain_name = GenerateProfiles.setup_temp_keychain(p12_path, '')
    work_dir = tempfile.mkdtemp()
    try:
        for file_name in sorted(os.listdir(profiles_path)):
            if not file_name.endswith('.mobileprovision'):
                continue
            source = os.path.join(profiles_path, file_name)

            # Decode, move the dates, encode again, then let GenerateProfiles re-sign it as usual.
            decoded = run_executable_with_output('security', arguments=['cms', '-D', '-i', source], check_result=True)
            plist_path = os.path.join(work_dir, file_name + '.plist')
            with open(plist_path, 'w') as file:
                file.write(decoded)
            run_executable_with_output('plutil', arguments=['-replace', 'CreationDate', '-date', creation, plist_path], check_result=True)
            run_executable_with_output('plutil', arguments=['-replace', 'ExpirationDate', '-date', expiration, plist_path], check_result=True)

            unsigned_profile = os.path.join(work_dir, file_name)
            run_executable_with_output('security', arguments=[
                'cms', '-S', '-k', keychain_name, '-N', signing_identity, '-i', plist_path, '-o', unsigned_profile
            ], check_result=True)

            GenerateProfiles.process_provisioning_profile(
                source=unsigned_profile,
                destination=source,
                certificate_data=certificate_data,
                signing_identity=signing_identity,
                keychain_name=keychain_name
            )
            print('RefreshFakeProfiles: {} now expires {}'.format(file_name, expiration))
    finally:
        GenerateProfiles.cleanup_temp_keychain(keychain_name)
        shutil.rmtree(work_dir, ignore_errors=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--path', required=True, help='The fake-codesigning directory (certs/ and profiles/).')
    parser.add_argument('--years', type=int, default=5)
    arguments = parser.parse_args()
    refresh(arguments.path, arguments.years)
