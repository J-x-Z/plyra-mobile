# SPDX-License-Identifier: GPL-3.0-only
"""Pure bounded selection of already scanned desktop metadata. No I/O or launch.

This helper consumes scan_catalog's bounded records, not an arbitrary external
catalogue. Its epoch is an observation token, never an execution capability.
"""
import re

MAX_REGISTRY = 64
MAX_RECORDS = 512
MAX_QUERY_BYTES = 256
EPOCH = re.compile(r'^[0-9a-f]{64}$')
BIDI = frozenset(range(0x202A, 0x202F)) | frozenset(range(0x2066, 0x206A))


class SelectionError(ValueError):
    pass


def _text(value, maximum):
    if not isinstance(value, str):
        raise SelectionError('selection_text_budget')
    try:
        if len(value.encode('utf-8')) > maximum: raise SelectionError('selection_text_budget')
    except UnicodeEncodeError as error:
        raise SelectionError('selection_text_encoding') from error
    if any(ord(ch) < 32 or 127 <= ord(ch) <= 159 or ord(ch) in BIDI for ch in value):
        raise SelectionError('selection_text_controls')
    return value


def select_catalogue(records, *, complete, source_epoch, search='', desktop_ids=(),
                     page=None, page_size=64, expected_source_epoch=None):
    """Return a fresh projection plus diagnostics without changing any records.

    Pages are 1-based and preserve scanner root/desktop-ID precedence order.
    Selection never bypasses an incomplete scan, selects an implicit first page,
    or grants availability. Search does not inspect Exec or filesystem paths.
    """
    if not isinstance(records, list) or len(records) > MAX_RECORDS or type(complete) is not bool:
        raise SelectionError('selection_record_budget')
    if not isinstance(source_epoch, str) or not EPOCH.fullmatch(source_epoch):
        raise SelectionError('selection_source_epoch')
    query = _text(search, MAX_QUERY_BYTES)
    if not isinstance(desktop_ids, (tuple, list)) or len(desktop_ids) > MAX_REGISTRY:
        raise SelectionError('selection_id_budget')
    requested = [_text(value, 512) for value in desktop_ids]
    if any(not value for value in requested) or len(set(requested)) != len(requested):
        raise SelectionError('selection_duplicate_or_empty_id')
    if type(page_size) is not int or not 1 <= page_size <= MAX_REGISTRY:
        raise SelectionError('selection_page_size')
    if page is not None and (type(page) is not int or not 1 <= page <= MAX_RECORDS):
        raise SelectionError('selection_page')
    if requested and page is not None:
        raise SelectionError('selection_ids_and_page_conflict')
    if page is None and page_size != MAX_REGISTRY:
        raise SelectionError('selection_page_size_requires_page')
    if expected_source_epoch is not None and (not isinstance(expected_source_epoch, str) or not EPOCH.fullmatch(expected_source_epoch)):
        raise SelectionError('selection_expected_epoch')

    by_id = {}
    matches = []
    folded = query.casefold()
    for record in records:
        if not isinstance(record, dict): raise SelectionError('selection_record_shape')
        identity = _text(record.get('desktop_id'), 512)
        title = _text(record.get('registry_title'), 320)
        name = _text(record.get('name'), 2048)
        reference = _text(record.get('app_ref'), 96)
        if not identity or identity in by_id or len(title) > 80 or not re.fullmatch(r'desktop\.[0-9a-f]{32}', reference):
            raise SelectionError('selection_record_identity')
        by_id[identity] = record
        if not folded or any(folded in value.casefold() for value in (identity, title, name, reference)):
            matches.append(record)

    mode = 'ids' if requested else 'page' if page is not None else 'search' if query else 'all'
    total_pages = max(1, (len(matches) + page_size - 1) // page_size)
    info = {'mode': mode, 'query': query, 'requested_desktop_ids': requested,
            'page': page, 'page_size': page_size, 'matched_count': len(matches),
            'total_pages': total_pages, 'selected_count': 0, 'selected_desktop_ids': [],
            'source_epoch': source_epoch, 'expected_source_epoch': expected_source_epoch,
            'valid': True, 'reason': '', 'missing_desktop_ids': []}
    chosen = []
    if expected_source_epoch is not None and expected_source_epoch != source_epoch:
        info.update(valid=False, reason='source_epoch_changed')
    elif not complete:
        info.update(valid=False, reason='incomplete_scan')
    elif requested:
        matching_ids = {record['desktop_id'] for record in matches}
        missing = [identity for identity in requested if identity not in matching_ids]
        if missing:
            info.update(valid=False, reason='requested_ids_missing_or_filtered', missing_desktop_ids=missing)
        else:
            chosen = [by_id[identity] for identity in requested]
    elif page is not None:
        if page > total_pages:
            info.update(valid=False, reason='page_out_of_range')
        else:
            start = (page - 1) * page_size
            chosen = matches[start:start + page_size]
    elif len(matches) > MAX_REGISTRY:
        # Backwards-compatible default: keep full diagnostics and do not truncate.
        info['reason'] = 'registry_max_64_requires_explicit_selection'
    else:
        chosen = matches

    ready = info['valid'] and not info['reason']
    projection = []
    if ready:
        info['selected_desktop_ids'] = [record['desktop_id'] for record in chosen]
        info['selected_count'] = len(chosen)
        projection = [{'app_ref': record['app_ref'], 'title': record['registry_title'], 'kind': 'external'} for record in chosen]
    return {'registry_ready': ready, 'registry_catalogue': projection, 'selection': info}
