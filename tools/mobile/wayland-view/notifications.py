# SPDX-License-Identifier: GPL-3.0-only
"""Opt-in freedesktop notification service for one Linux session.

No monitoring, replacement of another service, or session bus activation.
Only plain text reaches the in-memory shell cache. Application-supplied
action keys stay here and are returned to the sender, never executed.
"""
import ctypes as c
from collections import OrderedDict
import json
import os
import sys
import time

NAME = b"org.freedesktop.Notifications"
PATH = b"/org/freedesktop/Notifications"
XML = b"""<node><interface name="org.freedesktop.Notifications">
 <method name="GetCapabilities"><arg type="as" direction="out"/></method>
 <method name="GetServerInformation">
  <arg type="s" direction="out"/><arg type="s" direction="out"/>
  <arg type="s" direction="out"/><arg type="s" direction="out"/>
 </method>
 <method name="Notify">
  <arg type="s"/><arg type="u"/><arg type="s"/><arg type="s"/><arg type="s"/>
  <arg type="as"/><arg type="a{sv}"/><arg type="i"/>
  <arg type="u" direction="out"/>
 </method>
 <method name="CloseNotification"><arg type="u"/></method>
 <signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal>
 <signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
</interface></node>"""


def plain(value, limit, multiline=False):
    """Bound text before JSON encoding, including RTL and embedded controls."""
    clean = []
    for ch in value[:limit]:
        code = ord(ch)
        if (code < 32 and not (multiline and ch in "\t\n")) or 127 <= code <= 159:
            ch = ' '
        if 0x202a <= code <= 0x202e or 0x2066 <= code <= 0x2069:
            continue
        clean.append(ch)
    return ''.join(clean).strip()


class Notices:
    def __init__(self, deliver, signal, clock=time.monotonic):
        self.rows = OrderedDict()
        self.deliver, self.signal, self.clock = deliver, signal, clock
        self.next_id = 1
        self.serial = 0
        self.budget, self.last = 32.0, clock()

    def notify(self, owner, app, replace, title, body, actions, urgency, timeout):
        now = self.clock()
        self.budget = min(32.0, self.budget + (now - self.last) * 12.0)
        self.last = now
        if self.budget < 1.0:
            raise ValueError("too many notifications")
        self.budget -= 1.0
        if replace and self.rows.get(replace, {}).get('owner') != owner:
            raise ValueError("unknown notification")
        if not replace and self.next_id > 2147483647:
            raise ValueError("notification limit")
        if len(self.rows) >= 24 and not replace:
            self.close(next(iter(self.rows)), 4)
        number = replace or self.next_id
        if not replace:
            self.next_id += 1
        self.serial += 1
        keys, buttons = {}, []
        for key, label in actions:
            if not key or len(key) > 256 or key in keys.values():
                continue
            caption = plain(label, 48)
            if not caption and key != "default":
                continue
            short_id = "a%d" % len(keys)
            keys[short_id] = key
            buttons.append(dict(id=short_id, label=caption or ""))
            if len(keys) == 3:
                break
        lifetime = (0 if urgency == 2 else 300_000) if timeout < 0 else timeout
        self.rows[number] = dict(owner=owner, serial=self.serial, keys=keys,
                                 until=now + lifetime/1000.0 if lifetime > 0 else None)
        self.rows.move_to_end(number)
        name = plain(app, 64) or 'Linux'
        self.deliver(dict(event='post', id=number, serial=self.serial, name=name,
                          title=plain(title, 64) or name, body=plain(body, 512, True),
                          urgency=min(2, max(0, urgency)), actions=buttons))
        return number

    def close(self, number, reason, owner=None):
        row = self.rows.get(number)
        if not row or (owner is not None and row['owner'] != owner):
            raise ValueError("unknown notification")
        del self.rows[number]
        self.deliver(dict(event='remove', id=number, serial=row['serial']))
        self.signal(row['owner'], b'NotificationClosed', number, reason)

    def expire(self):
        now = self.clock()
        for key, row in list(self.rows.items()):
            if row['until'] is not None and now >= row['until']:
                self.close(key, 1)

    def reply(self, data):
        if not isinstance(data, dict):
            return
        number = data.get('id')
        row = self.rows.get(number) if type(number) is int else None
        if not row or data.get('serial') != row['serial']:
            return
        if data.get('event') == 'action':
            action = data.get('action')
            if not isinstance(action, str) or action not in row['keys']:
                return
            self.signal(row['owner'], b'ActionInvoked', number, row['keys'][action])
        elif data.get('event') != 'dismiss':
            return
        self.close(number, 2)


# GLib's session bus and GVariant APIs. One event loop, including stdin and
# expiry, avoids a polling worker or a required Python GI installation.
P, S, U, I, Z = c.c_void_p, c.c_char_p, c.c_uint, c.c_int, c.c_size_t
METHOD = c.CFUNCTYPE(None, P, S, S, S, S, P, P, P)
OWNER = c.CFUNCTYPE(None, P, S, P)
WATCH = c.CFUNCTYPE(I, I, U, P)
TICK = c.CFUNCTYPE(I, P)


class Table(c.Structure):
    _fields_ = [('method_call', METHOD), ('reserved', P * 10)]


class Gio:
    def __init__(self):
        lib = c.CDLL('libgio-2.0.so.0')

        def bind(name, result, *args):
            func = getattr(lib, 'g_' + name)
            func.restype, func.argtypes = result, list(args)
            return func

        self.loop = bind('main_loop_new', P, P, I)(None, 0)
        self.run = bind('main_loop_run', None, P)
        self.stop = bind('main_loop_quit', None, P)
        self.watch = bind('unix_fd_add', U, I, U, WATCH, P)
        self.timeout = bind('timeout_add', U, U, TICK, P)
        self.own = bind('bus_own_name', U, I, S, I, OWNER, OWNER, OWNER, P, P)
        self.unown = bind('bus_unown_name', None, U)
        self.info = bind('dbus_node_info_new_for_xml', P, S, P)(XML, None)
        self.interface = bind('dbus_node_info_lookup_interface', P, P, S)(self.info, NAME)
        self.register = bind('dbus_connection_register_object', U, P, S, P, P, P, P, P)
        self.emit = bind('dbus_connection_emit_signal', I, P, S, S, S, S, P, P)
        self.respond = bind('dbus_method_invocation_return_value', None, P, P)
        self.error = bind('dbus_method_invocation_return_dbus_error', None, P, S, S)
        self.child = bind('variant_get_child_value', P, P, Z)
        self.count = bind('variant_n_children', Z, P)
        self.unref = bind('variant_unref', None, P)
        self.text = bind('variant_get_string', S, P, P)
        self.uint = bind('variant_get_uint32', U, P)
        self.integer = bind('variant_get_int32', I, P)
        self.byte = bind('variant_get_byte', c.c_ubyte, P)
        self.lookup = bind('variant_lookup_value', P, P, S, S)
        self.size = bind('variant_get_size', Z, P)
        self.number = bind('variant_new_uint32', P, U)
        self.string = bind('variant_new_string', P, S)
        self.strings = bind('variant_new_strv', P, P, c.c_ssize_t)
        self.tuple = bind('variant_new_tuple', P, P, Z)

    def values(self, *children):
        return self.tuple((P * len(children))(*children), len(children))

    def read(self, args, index, convert):
        child = self.child(args, index)
        try:
            return convert(child)
        finally:
            self.unref(child)

    def content(self, item):
        if self.size(item) > 16384:
            raise ValueError('message too long')
        return self.text(item, None).decode('utf-8')

    def urgency(self, hints):
        value = self.lookup(hints, b"urgency", b"y")
        if not value:
            return 1
        try:
            return self.byte(value)
        finally:
            self.unref(value)

    def actions(self, args):
        return [(self.read(args, i, self.content), self.read(args, i + 1, self.content))
                for i in range(0, min(12, self.count(args) - 1), 2)]


def serve():
    g = Gio()
    bus = None
    incoming = bytearray()

    def deliver(message):
        try:
            print(json.dumps(message, ensure_ascii=False, separators=(',', ':')), flush=True)
        except OSError:
            g.stop(g.loop)

    def signal(owner, member, number, value):
        last = g.number(value) if type(value) is int else g.string(value.encode())
        g.emit(bus, owner, PATH, NAME, member, g.values(g.number(number), last), None)

    notices = Notices(deliver, signal)

    @METHOD
    def call(_conn, sender, _path, _interface, method, args, invocation, _data):
        try:
            if method == b'GetServerInformation':
                result = g.values(*(g.string(part) for part in (b'Plyra Mobile', b'Plyra', b'1', b'1.2')))
            elif method == b'GetCapabilities':
                result = g.values(g.strings((S * 2)(b'body', b'actions'), 2))
            elif method == b'CloseNotification':
                notices.close(g.read(args, 0, g.uint), 3, sender)
                result = g.values()
            elif method == b'Notify' and g.size(args) <= 2097152:
                number = notices.notify(sender, g.read(args, 0, g.content), g.read(args, 1, g.uint),
                                        g.read(args, 3, g.content), g.read(args, 4, g.content),
                                        g.read(args, 5, g.actions), g.read(args, 6, g.urgency),
                                        g.read(args, 7, g.integer))
                result = g.values(g.number(number))
            else:
                raise ValueError('invalid message')
            g.respond(invocation, result)
        except (ValueError, OverflowError):
            g.error(invocation, b'org.freedesktop.DBus.Error.InvalidArgs', b'Invalid notification')

    table = Table()
    table.method_call = call

    @OWNER
    def register(conn, _name, _data):
        nonlocal bus
        bus = conn
        if not g.register(conn, PATH, g.interface, c.byref(table), None, None, None):
            g.stop(g.loop)

    @OWNER
    def acquired(_conn, _name, _data):
        deliver(dict(event='ready'))

    @OWNER
    def lost(_conn, _name, _data):
        deliver(dict(event='inactive'))
        g.stop(g.loop)

    @WATCH
    def read(fd, _flags, _data):
        try:
            data = os.read(fd, 4096)
            if not data:
                raise EOFError
            incoming.extend(data)
            while b'\n' in incoming:
                line, _, rest = incoming.partition(b'\n')
                incoming[:] = rest
                if len(line) > 1024:
                    raise ValueError
                notices.reply(json.loads(line))
            if len(incoming) > 1024:
                raise ValueError
            return 1
        except (OSError, EOFError, ValueError):
            g.stop(g.loop)
            return 0

    @TICK
    def expire(_data):
        notices.expire()
        return 1

    g.watch(0, 1 | 8 | 16, read, None)  # G_IO_IN, ERR and HUP
    g.timeout(200, expire, None)
    # Session only, DO_NOT_QUEUE. Never ask another desktop service to exit.
    token = g.own(2, NAME, 4, register, acquired, lost, None, None)
    g.run(g.loop)
    g.unown(token)


if __name__ == '__main__':
    if (sys.argv[1:] != ['--serve'] or sys.platform != 'linux'
            or not os.environ.get('DBUS_SESSION_BUS_ADDRESS', '').startswith('unix:')):
        sys.exit(2)
    serve()
