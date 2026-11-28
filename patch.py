#!/usr/bin/env python3
import argparse
import hashlib
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import tempfile


DEFAULT_SOURCE = Path('/Applications/Telegram.app')
EXECUTABLE = Path('Contents/MacOS/Telegram')
INFO_PLIST = Path('Contents/Info.plist')
ICON_RESOURCE = Path('Contents/Resources/AppIconOverride.icns')
SOURCE_SHA256 = 'cd39ef34938e9cf8f228998962d7fd148a53f870b31496b116c17093aa28a08e'
ARM64_SLICE_OFFSET = 0x6040000
TEXT_BASE = 0x100000000
TEXT_PADDING = 0x104418DC0
TEXT_END = 0x10441C000


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def executable_offset(address):
    return ARM64_SLICE_OFFSET + address - TEXT_BASE


def branch(source, target, *, link=False):
    delta = target - source
    if delta % 4 or not -(1 << 27) <= delta < (1 << 27):
        raise ValueError('ARM64 branch target out of range')
    opcode = 0x94000000 if link else 0x14000000
    return opcode | ((delta // 4) & 0x03FFFFFF)


def assemble(directory):
    assembly = Path(__file__).with_name('sidebar_order.S').resolve()
    obj = directory / 'sidebar_order.o'
    run('xcrun', 'clang', '-target', 'arm64-apple-macos11', '-c', assembly, '-o', obj)
    data = obj.read_bytes()
    if struct.unpack_from('<III', data) != (0xFEEDFACF, 0x0100000C, 0):
        raise ValueError('Unexpected architecture in assembled object')

    command = 32
    text = None
    for _ in range(struct.unpack_from('<I', data, 16)[0]):
        kind, size = struct.unpack_from('<II', data, command)
        if kind == 0x19:
            sections = struct.unpack_from('<I', data, command + 64)[0]
            for index in range(sections):
                section = command + 72 + index * 80
                name, segment, address, length, offset = struct.unpack_from('<16s16sQQI', data, section)
                if name.rstrip(b'\0') == b'__text' and segment.rstrip(b'\0') == b'__TEXT':
                    text = bytearray(data[offset:offset + length])
                    text_address = address
                    if struct.unpack_from('<I', data, section + 60)[0]:
                        raise ValueError('Assembled code contains unresolved relocations')
        command += size
    if text is None or len(text) > TEXT_END - TEXT_PADDING:
        raise ValueError('Assembled code does not fit in the executable padding')

    nm = run('xcrun', 'nm', '-gU', obj, capture_output=True, text=True).stdout
    symbols = {}
    for line in nm.splitlines():
        address, _, name = line.split()
        relative = int(address, 16) - text_address
        if not 0 <= relative < len(text) or relative % 4:
            raise ValueError(f'Unexpected assembled symbol location for {name}')
        symbols[name] = TEXT_PADDING + relative
    calls = {
        '_call_send_message': 0x103C75D7C,
        '_call_move_filters': 0x1012A5A94,
        '_call_retain_array': 0x103C76664,
        '_call_release_array': 0x103C7664C,
    }
    references = {
        '_ref_defaults_class': 0x1048095A8,
        '_ref_standard_defaults': 0x1048054B0,
        '_ref_string_class': 0x104809710,
        '_ref_make_string': 0x104805790,
        '_ref_read_integer': 0x1048001A8,
        '_ref_write_integer': 0x1048001F0,
        '_ref_bundle_class': 0x1048095B0,
        '_ref_main_bundle': 0x104804090,
        '_ref_bundle_image': 0x1047FE1F0,
    }
    for name, target in calls.items():
        address = symbols[name]
        struct.pack_into('<I', text, address - TEXT_PADDING, branch(address, target))
    for name, target in references.items():
        address = symbols[name]
        struct.pack_into('<i', text, address - TEXT_PADDING, target - address)
    return text, symbols


def modify_executable(executable, code, symbols, *, custom_icon=False):
    instructions = (
        (0x10129EC4C, 0x91008298, branch(0x10129EC4C, symbols['_remember_all_chats'], link=True)),
        (0x10129EC60, 0xAD410301, branch(0x10129EC60, symbols['_sidebar_folder_row'], link=True)),
        # Include the first folder in the existing drag range.
        (0x1012A0658, 0x12000001, 0x52800021),
        (0x1012A1248, 0xA9410A81, branch(0x1012A1248, symbols['_sidebar_drop'])),
    )
    if custom_icon:
        instructions += (
            (0x100E8C084, 0xAA1703E2, branch(0x100E8C084, symbols['_use_bundle_icon'], link=True)),
        )
    with executable.open('r+b') as file:
        if hashlib.file_digest(file, 'sha256').hexdigest() != SOURCE_SHA256:
            raise ValueError('Executable does not match the stock build. Use --source with an unmodified Telegram 13.3.0 (283602) app.')
        for address, original, _ in instructions:
            file.seek(executable_offset(address))
            if file.read(4) != struct.pack('<I', original):
                raise ValueError(f'Original instruction did not match at {address:#x}')
        file.seek(executable_offset(TEXT_PADDING))
        if file.read(len(code)) != bytes(len(code)):
            raise ValueError('Executable padding was not empty')
        file.seek(executable_offset(TEXT_PADDING))
        file.write(code)
        for address, _, patched in instructions:
            file.seek(executable_offset(address))
            file.write(struct.pack('<I', patched))


def create_copy(source, destination, icon=None):
    source = source.resolve(strict=True)
    if source.suffix != '.app' or not source.is_dir():
        raise ValueError('Source must be an original Telegram .app bundle')
    if destination.suffix != '.app' or destination.exists() or destination.is_symlink():
        raise ValueError('Output must be a new .app path')
    destination = destination.resolve()
    if destination.is_relative_to(source):
        raise ValueError('Output must be outside the source bundle')
    with (source / INFO_PLIST).open('rb') as file:
        info = plistlib.load(file)
    if (info.get('CFBundleIdentifier'), info.get('CFBundleShortVersionString'), info.get('CFBundleVersion')) != (
        'ru.keepcoder.Telegram', '13.3.0', '283602'
    ):
        raise ValueError('Source must be Telegram 13.3.0 build 283602')

    if icon is not None:
        with icon.open('rb') as file:
            header = file.read(8)
        if header[:4] != b'icns' or int.from_bytes(header[4:], 'big') != icon.stat().st_size:
            raise ValueError('Custom icon must be a valid .icns file')

    with tempfile.TemporaryDirectory(prefix='.telegram-sidebar-', dir=destination.parent) as staging:
        directory = Path(staging)
        code, symbols = assemble(directory)
        copy = directory / destination.name
        run('/usr/bin/ditto', '--noextattr', '--norsrc', '--noqtn', source, copy)
        output_files = (EXECUTABLE, INFO_PLIST, ICON_RESOURCE) if icon is not None else (EXECUTABLE,)
        for output_file in output_files:
            if not (copy / output_file).resolve().is_relative_to(copy):
                raise ValueError(f'Unexpected link outside the copied bundle at {output_file}')
        modify_executable(copy / EXECUTABLE, code, symbols, custom_icon=icon is not None)
        if icon is not None:
            shutil.copyfile(icon, copy / ICON_RESOURCE)
            info['CFBundleIconFile'] = ICON_RESOURCE.name
            info.pop('CFBundleIconName', None)
            with (copy / INFO_PLIST).open('wb') as file:
                plistlib.dump(info, file)
        run('/usr/bin/codesign', '--force', '--sign', '-', '--timestamp=none',
            '--preserve-metadata=identifier,entitlements', copy)
        run('/usr/bin/codesign', '--verify', '--strict', '--deep', copy)
        if destination.exists() or destination.is_symlink():
            raise ValueError('The output path appeared while building the copy')
        copy.rename(destination)
    return destination


def main():
    parser = argparse.ArgumentParser(description='Enable dragging All Chats on a copy of Telegram 13.3.0 (283602), Apple Silicon.')
    parser.add_argument('output', type=Path, help='Path for a new .app bundle')
    parser.add_argument('--source', type=Path, default=DEFAULT_SOURCE, help=f'Pristine Telegram bundle (default: {DEFAULT_SOURCE})')
    parser.add_argument('--icon', type=Path, help='Set a custom Finder and Dock icon for this copy')
    args = parser.parse_args()
    try:
        icon = args.icon.expanduser() if args.icon is not None else None
        destination = create_copy(args.source.expanduser(), args.output.expanduser(), icon)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f'{error}\n')
    print(f'Draggable All Chats: {destination}')


if __name__ == '__main__':
    main()
