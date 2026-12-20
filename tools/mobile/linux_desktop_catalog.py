#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Bounded read-only Linux desktop recognition. Never execute an Exec string.

Default roots follow XDG precedence, with Flatpak/Snap exported desktop roots
added only when absent. Explicit --applications-dir roots support offline tests.
The optional fresh projection has only five fields and conveys no authority.
Search, explicit desktop-ID selection and 1-based paging never truncate a
directory implicitly. Detailed reports retain the full bounded scan result.
"""
import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys

from linux_catalog_selection import SelectionError, select_catalogue

SCHEMA = 'plyra.mobile.linux-desktop-catalog'
BACKEND = 'linux-desktop'
MAX_PROJECTION = 32768
MAX_REPORT = 1024 * 1024
# Real translated Firefox/KDE desktop files exceed 128 keys in one group.
# Keep the former aggregate ceiling (32 groups * 128 keys), while allowing
# translations to be concentrated in a group. Source bytes remain <=64 KiB.
MAX_GROUP_KEYS = 1024
MAX_DESKTOP_KEYS = 4096
MAX_LOCALIZED_NAMES = 256
KEY = re.compile(r'^[A-Za-z0-9-]+(?:\[([A-Za-z0-9_.@-]{1,64})\])?$')
LOCALE = re.compile(r'^([A-Za-z]{2,3})(?:_([A-Za-z0-9]{2,8}))?(?:\.[A-Za-z0-9_-]+)?(?:@([A-Za-z0-9_-]{1,32}))?$')
APP_MARKER = re.compile(r'^[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+){2,}$')
SNAP_MARKER = re.compile(r'^[a-z0-9][a-z0-9-]*(?:_[a-z0-9]{1,10})?$')
BIDI = frozenset(range(0x202A, 0x202F)) | frozenset(range(0x2066, 0x206A))


@dataclass(frozen=True)
class Limits:
    desktop_files: int = 4096
    filesystem_entries: int = 16384
    directories: int = 512
    depth: int = 8
    file_bytes: int = 65536
    input_bytes: int = 32 * 1024 * 1024
    records: int = 512
    roots: int = 32


class CatalogError(ValueError):
    pass


def _text(value, maximum=4096, controls=False):
    if not isinstance(value, str) or len(value.encode('utf-8')) > maximum:
        raise CatalogError('value_budget')
    if '\0' in value or any(ord(ch) in BIDI or (ord(ch) < 32 or 127 <= ord(ch) <= 159) and not controls for ch in value):
        raise CatalogError('value_controls')
    return value


def decode_value(raw):
    """Desktop string escapes only; no environment, shell or field expansion."""
    output = []
    index = 0
    escapes = {'s': ' ', 'n': '\n', 't': '\t', 'r': '\r', '\\': '\\'}
    while index < len(raw):
        if raw[index] != '\\':
            output.append(raw[index]); index += 1
            continue
        index += 1
        if index >= len(raw) or raw[index] not in escapes:
            raise CatalogError('invalid_string_escape')
        output.append(escapes[raw[index]]); index += 1
    return ''.join(output)


def parse_desktop(raw):
    if not isinstance(raw, bytes) or not raw or len(raw) > 65536:
        raise CatalogError('desktop_byte_bound')
    try:
        text = raw.decode('utf-8', errors='strict')
    except UnicodeDecodeError as error:
        raise CatalogError('invalid_utf8') from error
    if '\0' in text or text.startswith('\ufeff'):
        raise CatalogError('invalid_desktop_encoding')
    groups = {}
    current = None
    total_keys = 0
    for raw_line in text.split('\n'):
        line = raw_line[:-1] if raw_line.endswith('\r') else raw_line
        stripped = line.strip(' \t')
        if not stripped or stripped.startswith('#'):
            continue
        if stripped.startswith('[') and stripped.endswith(']'):
            name = stripped[1:-1]
            if not name or any(ord(ch) < 32 or ord(ch) > 126 or ch in '[]' for ch in name) or name in groups:
                raise CatalogError('duplicate_or_invalid_group')
            if not groups and name != 'Desktop Entry':
                raise CatalogError('desktop_entry_must_be_first')
            groups[name] = {}; current = groups[name]
            if len(groups) > 32:
                raise CatalogError('group_budget')
            continue
        if current is None or '=' not in line:
            raise CatalogError('invalid_entry_line')
        key, value = line.split('=', 1)
        key = key.strip(' \t'); value = value.lstrip(' \t')
        if not KEY.fullmatch(key) or key in current:
            raise CatalogError('duplicate_or_invalid_key')
        if len(current) >= MAX_GROUP_KEYS or total_keys >= MAX_DESKTOP_KEYS:
            raise CatalogError('desktop_key_budget')
        if len(value.encode('utf-8')) > 8192:
            raise CatalogError('raw_value_budget')
        current[key] = value
        total_keys += 1
    if 'Desktop Entry' not in groups:
        raise CatalogError('missing_desktop_entry')
    return groups['Desktop Entry']


def locale_candidates(locale):
    if locale in ('', 'C', 'POSIX') or locale.startswith('C.'):
        return []
    match = LOCALE.fullmatch(locale)
    if not match:
        raise CatalogError('invalid_locale')
    language, country, modifier = match.groups()
    values = []
    if country and modifier: values.append(language + '_' + country + '@' + modifier)
    if country: values.append(language + '_' + country)
    if modifier: values.append(language + '@' + modifier)
    values.append(language)
    return values


def _locale_without_encoding(value):
    if value in ('C', 'POSIX') or value.startswith('C.'): return value.split('.', 1)[0]
    match = LOCALE.fullmatch(value)
    if not match: raise CatalogError('invalid_name_locale')
    language, country, modifier = match.groups()
    return language + ('_' + country if country else '') + ('@' + modifier if modifier else '')


def _boolean(entry, key):
    if key not in entry: return False
    value = entry[key].strip(' \t')
    if value not in ('true', 'false'):
        raise CatalogError('invalid_boolean_' + key)
    return value == 'true'


def _list_value(raw):
    if not raw: return []
    # These metadata keys contain identifiers, not escaped command arguments.
    value = decode_value(raw)
    values = value.split(';')
    if values[-1] == '': values.pop()
    if len(values) > 64 or any(not item or ';' in item for item in values):
        raise CatalogError('invalid_identifier_list')
    return [_text(item, 256) for item in values]


def default_application_dirs(env=None):
    env = os.environ if env is None else env
    home = Path(env.get('HOME', str(Path.home())))
    if not home.is_absolute(): home = Path.home()
    data_home = Path(env.get('XDG_DATA_HOME', ''))
    if not str(env.get('XDG_DATA_HOME', '')) or not data_home.is_absolute(): data_home = home / '.local/share'
    directories = [data_home / 'applications']
    data_dirs = env.get('XDG_DATA_DIRS') or '/usr/local/share:/usr/share'
    absolute_dirs = [Path(value) for value in data_dirs.split(':') if value and Path(value).is_absolute()]
    if not absolute_dirs: absolute_dirs = [Path('/usr/local/share'), Path('/usr/share')]
    directories.extend(path / 'applications' for path in absolute_dirs)
    directories.extend((data_home / 'flatpak/exports/share/applications',
                        Path('/var/lib/flatpak/exports/share/applications'),
                        Path('/var/lib/snapd/desktop/applications')))
    return list(dict.fromkeys(str(path) for path in directories))


def _root_kind(root):
    value = root.as_posix()
    if value.endswith('/flatpak/exports/share/applications'): return 'flatpak'
    if value.endswith('/snapd/desktop/applications'): return 'snap'
    return 'native'


def _try_exec(value, path_dirs):
    if not value: return {'specified': False, 'available': None, 'resolved_path': ''}
    value = _text(decode_value(value), 4096)
    candidate = Path(value)
    if candidate.is_absolute():
        candidates = [candidate]
    elif '/' not in value and '\\' not in value:
        candidates = [Path(directory) / value for directory in path_dirs]
    else:
        return {'specified': True, 'available': False, 'resolved_path': ''}
    for path in candidates:
        try:
            info = path.stat()
            if stat.S_ISREG(info.st_mode) and os.access(path, os.X_OK):
                return {'specified': True, 'available': True, 'resolved_path': str(path.resolve())}
        except OSError:
            pass
    return {'specified': True, 'available': False, 'resolved_path': ''}


def _normalize(entry, identity, root_kind, locale, current_desktops, path_dirs):
    if decode_value(entry.get('Type', '')) != 'Application': return None, 'not_application'
    if _boolean(entry, 'Hidden'): return None, 'hidden'
    if _boolean(entry, 'NoDisplay'): return None, 'no_display'
    only = _list_value(entry.get('OnlyShowIn', ''))
    excluded = _list_value(entry.get('NotShowIn', ''))
    if set(only) & set(excluded): raise CatalogError('conflicting_desktop_visibility')
    visible = 'OnlyShowIn' not in entry
    for desktop in current_desktops:
        if desktop in only:
            visible = True; break
        if desktop in excluded:
            visible = False; break
    if not visible: return None, 'desktop_environment_filtered'
    if 'Name' not in entry: raise CatalogError('missing_default_name')
    names = {'': _text(decode_value(entry['Name']), 2048)}
    if not names['']: raise CatalogError('empty_default_name')
    for key, raw in entry.items():
        if key.startswith('Name['):
            if len(names) >= MAX_LOCALIZED_NAMES: raise CatalogError('localized_name_budget')
            names[key[5:-1]] = _text(decode_value(raw), 2048)
    normalized_names = {}
    unsupported_name_locales = []
    for tag in names:
        # KDE ships the pseudo-locale x-test. Preserve bounded raw metadata,
        # but unsupported tags cannot participate in current-locale selection.
        if tag and not LOCALE.fullmatch(tag) and tag not in ('C', 'POSIX') and not tag.startswith('C.'):
            unsupported_name_locales.append(tag)
            continue
        normalized = _locale_without_encoding(tag) if tag else ''
        if normalized in normalized_names and names[normalized_names[normalized]] != names[tag]:
            raise CatalogError('ambiguous_name_locale')
        normalized_names[normalized] = tag
    chosen_locale = next((normalized_names[key] for key in locale_candidates(locale) if key in normalized_names and names[normalized_names[key]]), '')
    name = names[chosen_locale]
    title = name[:80]
    while len(title.encode('utf-8')) > 320: title = title[:-1]
    dbus = _boolean(entry, 'DBusActivatable')
    exec_raw = entry.get('Exec', '')
    _text(exec_raw, 8192)
    if not exec_raw.strip() and not dbus: raise CatalogError('missing_exec_or_dbus')
    try_exec = _try_exec(entry.get('TryExec', ''), path_dirs)
    if try_exec['specified'] and not try_exec['available']: return None, 'try_exec_unavailable'
    flatpak = _text(decode_value(entry.get('X-Flatpak', '')), 255)
    snap = _text(decode_value(entry.get('X-SnapInstanceName', '')), 255)
    if flatpak and not APP_MARKER.fullmatch(flatpak): raise CatalogError('invalid_flatpak_marker')
    if snap and not SNAP_MARKER.fullmatch(snap): raise CatalogError('invalid_snap_marker')
    if flatpak and snap or flatpak and root_kind == 'snap' or snap and root_kind == 'flatpak':
        raise CatalogError('conflicting_package_markers')
    kind = 'flatpak' if flatpak else 'snap' if snap else root_kind
    evidence = ('X-Flatpak' if flatpak else 'X-SnapInstanceName' if snap else 'standard_directory')
    app_ref = 'desktop.' + hashlib.sha256(identity.encode('utf-8')).hexdigest()[:32]
    # Terminal is per-application metadata. A malformed value rejects this
    # identity, still masking any lower-priority duplicate. Never guess false.
    # Filesystem failures and incomplete scans continue to fail closed.
    try:
        terminal = _boolean(entry, 'Terminal')
    except CatalogError:
        return None, 'invalid_boolean_Terminal'
    return {'desktop_id': identity, 'app_ref': app_ref, 'name': name, 'name_locale': chosen_locale,
            'localized_names': names, 'unsupported_name_locales': unsupported_name_locales,
            'registry_title': title, 'title_truncated': title != name,
            'icon': _text(decode_value(entry.get('Icon', '')), 4096), 'exec_raw': exec_raw,
            'try_exec': try_exec, 'dbus_activatable': dbus, 'terminal': terminal,
            'categories': _list_value(entry.get('Categories', '')),
            'source_kind': kind, 'source_evidence': evidence, 'package_id_hint': flatpak or snap,
            'package_manager_verified': False, 'available': False, 'launchable': False,
            'exec_interpreted': False}, ''


def scan_catalog(application_dirs, *, locale='', current_desktops=(), path_dirs=(), limits=Limits(),
                 search='', desktop_ids=(), page=None, page_size=64, expected_source_epoch=None):
    locale_candidates(locale)
    defaults = Limits()
    if not isinstance(limits, Limits) or any(type(value) is not int or not 0 < value <= getattr(defaults, key) for key, value in vars(limits).items()):
        raise CatalogError('invalid_or_expanded_limits')
    roots = list(dict.fromkeys(_text(str(Path(value).absolute()), 4096) for value in application_dirs))
    if len(roots) > limits.roots: raise CatalogError('root_budget')
    path_dirs = list(dict.fromkeys(_text(str(Path(value)), 4096) for value in path_dirs if Path(value).is_absolute()))
    if len(path_dirs) > 64: raise CatalogError('path_directory_budget')
    current_desktops = tuple(_text(item, 128) for item in current_desktops)
    if len(current_desktops) > 16: raise CatalogError('desktop_environment_budget')
    report = {'schema': SCHEMA, 'version': 1, 'backend_id': BACKEND,
              'registry_ready': False, 'registry_catalogue': [], 'complete': True,
              'recognition_only': True, 'execution_permitted': False,
              'locale': locale, 'current_desktops': list(current_desktops),
              'roots': roots, 'records': [], 'rejected': [], 'diagnostics': [],
              'stats': {'desktop_files': 0, 'filesystem_entries': 0, 'directories': 0, 'bytes_read': 0}}
    seen = set()
    observation_hash = hashlib.sha256()

    def observe(kind, value):
        # Length-delimited canonical data, not timestamps or a global filesystem
        # transaction. Only paths already admitted by the bounded scanner enter.
        raw = json.dumps([kind, value], ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8')
        observation_hash.update(len(raw).to_bytes(8, 'big'))
        observation_hash.update(raw)

    observe('scan-v1', {'roots': roots, 'locale': locale, 'desktops': list(current_desktops),
                        'path_dirs': path_dirs, 'limits': vars(limits)})

    def problem(path, reason):
        report['complete'] = False
        observe('problem', [str(path), reason])
        if len(report['diagnostics']) < 128: report['diagnostics'].append({'path': str(path), 'reason': reason})

    def reject(identity, path, reason):
        # A known desktop ID is already reserved in seen. Excluding this
        # entry must neither expose its shadow nor invalidate other IDs.
        observe('filtered', [identity, reason])
        if len(report['rejected']) < 512:
            report['rejected'].append({'desktop_id': identity, 'path': str(path), 'reason': reason})

    def walk(path, depth):
        if depth > limits.depth: raise CatalogError('directory_depth_budget')
        report['stats']['directories'] += 1
        if report['stats']['directories'] > limits.directories: raise CatalogError('directory_budget')
        entries = []
        with os.scandir(path) as directory:
            for item in directory:
                report['stats']['filesystem_entries'] += 1
                if report['stats']['filesystem_entries'] > limits.filesystem_entries: raise CatalogError('filesystem_entry_budget')
                entries.append(item)
        result = []
        for item in sorted(entries, key=lambda value: value.name):
            if item.is_dir(follow_symlinks=False):
                if not item.name.startswith('.'): result.extend(walk(Path(item.path), depth + 1))
            elif item.name.endswith('.desktop'):
                result.append(Path(item.path))
            elif item.is_symlink() and item.is_dir():
                problem(item.path, 'symlink_directory_not_scanned')
        return result

    for priority, root_name in enumerate(roots):
        supplied = Path(root_name)
        if not supplied.exists():
            observe('root-missing', root_name)
            if supplied.is_symlink(): problem(supplied, 'broken_root_symlink')
            continue
        try:
            if not supplied.is_dir(): raise CatalogError('root_not_directory')
            root = supplied.resolve(strict=True)
            kind = _root_kind(supplied)
            observe('root', [priority, root_name, str(root), kind])
            paths = walk(root, 0)
            identities = {}
            for path in paths:
                relative = path.relative_to(root).as_posix()
                _text(relative, 4096)
                identity = relative.replace('/', '-')
                if len(identity.encode('utf-8')) > 512: raise CatalogError('desktop_id_budget')
                identities.setdefault(identity, []).append(path)
            for identity, variants in sorted(identities.items()):
                if identity in seen:
                    observe('shadowed', [priority, identity])
                    if len(report['rejected']) < 512: report['rejected'].append({'desktop_id': identity, 'reason': 'shadowed_by_higher_priority'})
                    continue
                seen.add(identity)  # Hidden, invalid and missing entries mask lower priorities.
                if len(variants) != 1:
                    problem(supplied, 'ambiguous_desktop_id_' + identity)
                    continue
                path = variants[0]
                report['stats']['desktop_files'] += 1
                if report['stats']['desktop_files'] > limits.desktop_files: raise CatalogError('desktop_file_budget')
                try:
                    linked = path.is_symlink()
                    if linked and kind != 'flatpak':
                        # Do not even resolve native launcher links, including
                        # broken links and cycles in a user's applications dir.
                        reject(identity, path, 'unapproved_desktop_symlink')
                        continue
                    target = path.resolve(strict=True)
                    if linked:
                        if len(root.parents) < 3 or not target.is_relative_to(root.parents[2]):
                            reject(identity, path, 'unapproved_desktop_symlink')
                            continue
                    elif target != path or not target.is_relative_to(root):
                        raise CatalogError('desktop_path_escape')
                    info = target.stat()
                    if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= limits.file_bytes: raise CatalogError('desktop_regular_byte_bound')
                    report['stats']['bytes_read'] += info.st_size
                    if report['stats']['bytes_read'] > limits.input_bytes: raise CatalogError('total_input_budget')
                    descriptor = os.open(target, os.O_RDONLY | getattr(os, 'O_NOFOLLOW', 0))
                    with os.fdopen(descriptor, 'rb') as handle:
                        opened = os.fstat(handle.fileno())
                        if (opened.st_ino, opened.st_dev, opened.st_size) != (info.st_ino, info.st_dev, info.st_size): raise CatalogError('desktop_changed')
                        raw = handle.read(limits.file_bytes + 1)
                        after = os.fstat(handle.fileno())
                    if len(raw) != info.st_size or opened.st_mtime_ns != after.st_mtime_ns or opened.st_size != after.st_size: raise CatalogError('desktop_changed')
                    source_sha = hashlib.sha256(raw).hexdigest()
                    observe('desktop', [priority, identity, str(path), str(target), len(raw), source_sha])
                    try:
                        entry = parse_desktop(raw)
                        record, reason = _normalize(entry, identity, kind, locale, current_desktops, path_dirs)
                    except CatalogError as error:
                        # We read this file completely. A malformed launcher
                        # does not make traversal or the other files incomplete.
                        reject(identity, path, str(error))
                        continue
                    if record is None:
                        reject(identity, path, reason)
                        continue
                    if len(report['records']) >= limits.records: raise CatalogError('recognized_record_budget')
                    record.update({'source_path': str(path), 'resolved_source_path': str(target),
                                   'applications_dir': str(supplied), 'priority': priority,
                                   'source_sha256': source_sha, 'source_bytes': len(raw)})
                    observe('recognized', [identity, record['name'], record['source_kind'], record['try_exec']])
                    report['records'].append(record)
                except (OSError, RuntimeError, CatalogError) as error:
                    problem(path, str(error) if isinstance(error, CatalogError) else 'desktop_read_error')
        except (OSError, RuntimeError, CatalogError) as error:
            problem(supplied, str(error) if isinstance(error, CatalogError) else 'directory_read_error')
            if isinstance(error, CatalogError) and str(error).endswith('_budget'): break
    report['source_epoch'] = observation_hash.hexdigest()
    report['source_id'] = 'desktop-scan.' + hashlib.sha256(json.dumps(roots, ensure_ascii=False, separators=(',', ':')).encode('utf-8')).hexdigest()
    report['source_epoch_scope'] = 'bounded_effective_desktop_observations_not_atomic_filesystem_snapshot'
    try:
        selected = select_catalogue(report['records'], complete=report['complete'], source_epoch=report['source_epoch'],
                                    search=search, desktop_ids=desktop_ids, page=page, page_size=page_size,
                                    expected_source_epoch=expected_source_epoch)
    except SelectionError as error:
        raise CatalogError(str(error)) from error
    report.update(selected)
    if report['selection']['reason'] and len(report['diagnostics']) < 128:
        report['diagnostics'].append({'path': '', 'reason': report['selection']['reason']})
    if len(json.dumps(report, ensure_ascii=False, indent=2).encode('utf-8')) + 1 > MAX_REPORT:
        report['records'] = []; report['rejected'] = []; report['diagnostics'] = [{'path': '', 'reason': 'report_byte_budget'}]
        report['complete'] = False; report['registry_ready'] = False; report['registry_catalogue'] = []
        report['selection'].update(valid=False, reason='report_byte_budget', selected_count=0, selected_desktop_ids=[])
    return report


def display_projection(report):
    value = {key: report[key] for key in ('schema', 'version', 'backend_id', 'registry_ready', 'registry_catalogue')}
    raw = (json.dumps(value, ensure_ascii=False, indent=2) + '\n').encode('utf-8')
    if len(raw) > MAX_PROJECTION: raise CatalogError('projection_byte_budget')
    return raw


def write_projection(path, raw):
    path = Path(path).absolute()
    if len(raw) > MAX_PROJECTION or any(parent.is_symlink() for parent in (path, *path.parents)):
        raise CatalogError('unsafe_projection_path_or_bytes')
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, 'O_NOFOLLOW', 0), 0o600)
    with os.fdopen(descriptor, 'wb') as handle:
        handle.write(raw)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--applications-dir', action='append', help='Explicit priority-ordered applications directory; replaces defaults')
    parser.add_argument('--locale', default=os.environ.get('LC_ALL') or os.environ.get('LC_MESSAGES') or os.environ.get('LANG') or '')
    parser.add_argument('--desktop', action='append', help='Current desktop identifier; replaces XDG_CURRENT_DESKTOP')
    parser.add_argument('--path-dir', action='append', help='Absolute TryExec search directory; replaces PATH')
    parser.add_argument('--projection-output', type=Path, help='Exclusive creation of a <=32KiB display-only JSON file')
    parser.add_argument('--search', default='', help='Bounded case-insensitive substring in desktop ID/name/title/app_ref; never Exec')
    selector = parser.add_mutually_exclusive_group()
    selector.add_argument('--select-desktop-id', action='append', help='Explicit exact desktop ID; repeat at most 64 times, in requested order')
    selector.add_argument('--page', type=int, help='Explicit 1-based page of recognized/search-matching entries; no implicit first page')
    parser.add_argument('--page-size', type=int, help='Entries per explicit page, 1..64 (default 64); requires --page')
    parser.add_argument('--expect-source-epoch', help='Refuse selection if the observed catalogue token differs from the earlier report')
    args = parser.parse_args(argv)
    if args.page_size is not None and args.page is None: parser.error('--page-size requires --page')
    report = scan_catalog(args.applications_dir or default_application_dirs(), locale=args.locale,
                          current_desktops=args.desktop or tuple(filter(None, os.environ.get('XDG_CURRENT_DESKTOP', '').split(':'))),
                          path_dirs=args.path_dir or tuple(filter(None, os.environ.get('PATH', '').split(os.pathsep))),
                          search=args.search, desktop_ids=args.select_desktop_id or (), page=args.page,
                          page_size=args.page_size if args.page_size is not None else 64,
                          expected_source_epoch=args.expect_source_epoch)
    if args.projection_output is not None: write_projection(args.projection_output, display_projection(report))
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report['complete'] and report['selection']['valid'] else 1


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, CatalogError) as error:
        print('Linux desktop catalogue: ' + str(error), file=sys.stderr)
        raise SystemExit(2)
