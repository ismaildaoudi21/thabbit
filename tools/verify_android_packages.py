"""Check actual APK/AAB native ABI coverage, dependencies and protected assets.

Example: python tools/verify_android_packages.py build/app/outputs/bundle/release/app-release.aab
This complements bundletool targeting, signature verification and zipalign.
"""

import argparse
import hashlib
import json
from pathlib import Path
import struct
import zipfile


ROOT = Path(__file__).resolve().parent.parent
ASSETS = {
    'assets/quran/warsh/warsh_quran_v10.json': '6f8883ee675e54a9a111623c3009e8af1d4168b04b4ac06166870be59078ad1d',
    'assets/quran/warsh/warsh_navigation_v1.json': 'fd82b9b357aca57e00f3d840cda2601c3a48299c6a4a37dfea9da8614cb348b4',
    'assets/fonts/warsh.10.ttf': 'e6347a1b4cf0ca32e9cb187a7db8c9ecee0d5e384269ca6a943373a34ff747fb',
    'assets/models/warsh_ctc_mobile/model.int8.onnx': '797d5706c8577dee3c877f0120ce5065b6ddf901f2245d5ca1fb09cc9df03c68',
    'assets/models/warsh_ctc_mobile/vocab.json': '1ab1e51d87ec2a2a5081a147712375b97cd3f010d4bbe2b45571d0e82fcbb93a',
    'assets/quran/ayah_resources_v1.json': 'fe4bd2cb3836b9e7a399b1d56d86eda236d1d0a6b3d11beb39ca557664804053',
}
LIBRARIES = {
    'libapp.so', 'libflutter.so', 'libdartjni.so',
    'libdatastore_shared_counter.so', 'libonnxruntime.so', 'libonnxruntime4j_jni.so',
}
SYSTEM_LIBRARIES = {
    'libandroid.so', 'libc.so', 'libdl.so', 'libEGL.so', 'libGLESv2.so',
    'libGLESv3.so', 'libjnigraphics.so', 'liblog.so', 'libm.so', 'libOpenSLES.so',
    'libvulkan.so', 'libz.so', 'libmediandk.so', 'libnativewindow.so',
    'libaaudio.so', 'libstdc++.so',
}
ABI_ELF = {'armeabi-v7a': (1, 40), 'arm64-v8a': (2, 183)}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def elf_info(data, abi):
    require(data[:4] == b'\x7fELF' and data[5] == 1, 'Expected little-endian ELF')
    elf_class = data[4]
    machine = struct.unpack_from('<H', data, 18)[0]
    require((elf_class, machine) == ABI_ELF[abi], f'Wrong ELF architecture for {abi}')
    if elf_class == 1:
        offset = struct.unpack_from('<I', data, 28)[0]
        size, count = struct.unpack_from('<HH', data, 42)
        entry_format, entry_size = '<iI', 8
    else:
        offset = struct.unpack_from('<Q', data, 32)[0]
        size, count = struct.unpack_from('<HH', data, 54)
        entry_format, entry_size = '<qQ', 16
    loads, alignments = [], []
    dynamic = None
    for i in range(count):
        pos = offset + i * size
        if elf_class == 1:
            kind, file_offset, address, _, file_size, _, _, align = struct.unpack_from('<8I', data, pos)
        else:
            kind, _, file_offset, address, _, file_size, _, align = struct.unpack_from('<II6Q', data, pos)
        if kind == 1:
            loads.append((address, file_size, file_offset))
            alignments.append(align)
        if kind == 2:
            dynamic = (file_offset, file_size)
    minimum_alignment = 16384 if abi == 'arm64-v8a' else 4096
    require(alignments and min(alignments) >= minimum_alignment,
            f'Insufficient ELF load alignment for {abi}: {alignments}')
    require(dynamic is not None, 'Missing ELF dynamic segment')
    string_address, needed = None, []
    for pos in range(dynamic[0], sum(dynamic), entry_size):
        tag, value = struct.unpack_from(entry_format, data, pos)
        if tag == 0:
            break
        if tag == 1:
            needed.append(value)
        if tag == 5:
            string_address = value
    require(string_address is not None, 'Missing ELF string table')
    string_offset = next(file_offset + string_address - address
                         for address, length, file_offset in loads
                         if address <= string_address < address + length)
    dependencies = []
    for index in needed:
        start = string_offset + index
        dependencies.append(data[start:data.index(b'\0', start)].decode('ascii'))
    return {'elf_bits': elf_class * 32, 'machine': machine,
            'load_alignment': min(alignments), 'needed': dependencies}


def verify(path, expected_abis):
    prefix = 'base/' if path.suffix == '.aab' else ''
    with zipfile.ZipFile(path) as archive:
        libraries = {}
        for name in archive.namelist():
            if name.startswith(prefix + 'lib/') and name.endswith('.so'):
                parts = name[len(prefix):].split('/')
                require(len(parts) == 3, f'Unexpected native library path: {name}')
                libraries.setdefault(parts[1], {})[parts[2]] = name
        require(set(libraries) == expected_abis,
                f'{path}: native ABIs {sorted(libraries)}; expected {sorted(expected_abis)}')
        native = {}
        for abi, entries in libraries.items():
            require(set(entries) == LIBRARIES,
                    f'{abi}: incomplete or changed native libraries: {sorted(entries)}')
            native[abi] = {}
            for library, name in entries.items():
                info = elf_info(archive.read(name), abi)
                missing = set(info['needed']) - SYSTEM_LIBRARIES - set(entries)
                require(not missing, f'{abi}/{library}: missing dependencies {sorted(missing)}')
                native[abi][library] = info
        for name, expected in ASSETS.items():
            with (ROOT / name).open('rb') as stream:
                require(hashlib.file_digest(stream, 'sha256').hexdigest() == expected,
                        f'Protected source changed: {name}')
            with archive.open(prefix + 'assets/flutter_assets/' + name) as stream:
                require(hashlib.file_digest(stream, 'sha256').hexdigest() == expected,
                        f'Protected packaged asset changed: {name}')
        require(not any(n.lower().endswith('.mp3') for n in archive.namelist()),
                'Unexpected bundled audio')
    with path.open('rb') as stream:
        digest = hashlib.file_digest(stream, 'sha256').hexdigest()
    return {'path': str(path), 'bytes': path.stat().st_size, 'sha256': digest,
            'protected_assets_verified': len(ASSETS), 'native': native}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('packages', nargs='+', type=Path)
    parser.add_argument('--abis', default='armeabi-v7a,arm64-v8a')
    parser.add_argument('--report', type=Path,
                        help='Save full verification metadata as UTF-8 JSON')
    args = parser.parse_args()
    abis = set(args.abis.split(','))
    require(abis <= ABI_ELF.keys(), 'Unsupported verification ABI')
    reports = [verify(path, abis) for path in args.packages]
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(reports, indent=2) + '\n', encoding='utf-8')
    for report in reports:
        display = dict(report)
        if args.report:
            display['native'] = {
                abi: {'libraries': len(entries),
                      'minimum_load_alignment': min(info['load_alignment'] for info in entries.values())}
                for abi, entries in report['native'].items()
            }
        print(json.dumps(display, indent=2))


if __name__ == '__main__':
    main()
