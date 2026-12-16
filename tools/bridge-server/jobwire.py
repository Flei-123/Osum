"""Map a queued bridge job to the (argument, payload) pair sent on the device wire.

jarvisd reads the first wire argument as the command word and the payload as
free data; see kernel/app/jarvisd/jdloop.fi and jdinput.fi.
"""

import base64

import legacy


def _write_payload(value):
    if not value.startswith('b64:'):
        return value.encode()
    try:
        return base64.b64decode(value[4:])
    except ValueError:
        return b''


def job_content(kind, target, value):
    """Return (content, payload) for one job; content becomes the hex wire argument."""
    target = target or ''
    value = value or ''
    if kind == 'write':
        return target, _write_payload(value)
    if kind in legacy.INPUT_KINDS:
        # Legacy input kinds carry their numbers in `value` (e.g. kind=mouse, value="10 20").
        return value or target, b''
    if kind == 'input':
        # WHY: `input type` / `input login` need the command word in the argument and the
        # text/account name as payload. Sending `value` as the argument made jarvisd see
        # the typed text as the input kind ("unknown input kind"). A value-only job is an
        # old caller that packed the whole command into `value`.
        if not target:
            return value, b''
        return target, value.encode()
    return target or value, b''
