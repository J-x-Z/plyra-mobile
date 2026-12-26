# SPDX-License-Identifier: GPL-3.0-only
"""Session-only SNI registry. The renderer remains the host. No menu or tooltip scraping."""
import os
import sys
import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

API = 'org.kde.StatusNotifierWatcher'
PROPS = 'org.freedesktop.DBus.Properties'


class Registry(dbus.service.Object):
    def __init__(self, channel):
        self.channel = channel
        self.items = {}
        super().__init__(channel, '/StatusNotifierWatcher')
        channel.add_signal_receiver(self.lost, signal_name='NameOwnerChanged',
                                    dbus_interface='org.freedesktop.DBus',
                                    bus_name='org.freedesktop.DBus')

    def lost(self, name, previous, current):
        if not previous or previous == current:
            return
        for item, (service, owner) in list(self.items.items()):
            if previous == owner and name in (owner, service):
                del self.items[item]
                self.StatusNotifierItemUnregistered(item)
                self.changed()

    @dbus.service.method(API, in_signature='s', out_signature='', sender_keyword='sender')
    def RegisterStatusNotifierItem(self, address, sender=None):
        if address.startswith('/'):
            name, path = sender, str(address)
        else:
            name, path = str(address), '/StatusNotifierItem'
        try:
            dbus.validate_object_path(path)
            dbus.validate_bus_name(name)
            owner = name if name.startswith(':') else self.channel.get_name_owner(name)
            if owner != sender:
                raise ValueError
        except (ValueError, TypeError, dbus.DBusException):
            raise dbus.exceptions.DBusException('Invalid sender or item address',
                                                name='org.freedesktop.DBus.Error.InvalidArgs')
        key = name + path
        if self.items.get(key) == (name, sender) or len(self.items) >= 128 or len(key) > 320:
            return
        self.items[key] = (name, sender)
        self.StatusNotifierItemRegistered(key)
        self.changed()

    @dbus.service.method(API, in_signature='s', out_signature='')
    def RegisterStatusNotifierHost(self, name):
        # The in-process Plyra host is present for the lifetime of the registry.
        pass

    @dbus.service.signal(API, signature='')
    def StatusNotifierHostRegistered(self):
        pass

    @dbus.service.signal(API, signature='s')
    def StatusNotifierItemRegistered(self, key):
        pass

    @dbus.service.signal(API, signature='s')
    def StatusNotifierItemUnregistered(self, key):
        pass

    @dbus.service.signal(PROPS, signature='sa{sv}as')
    def PropertiesChanged(self, interface, values, invalidated):
        pass

    def changed(self):
        self.PropertiesChanged(API, {'RegisteredStatusNotifierItems':
                               dbus.Array(list(self.items), signature='s')}, [])

    @dbus.service.method(PROPS, in_signature='s', out_signature='a{sv}')
    def GetAll(self, interface):
        if interface not in (API, ''):
            return {}
        return {'ProtocolVersion': dbus.Int32(0),
                'IsStatusNotifierHostRegistered': dbus.Boolean(True),
                'RegisteredStatusNotifierItems': dbus.Array(list(self.items), signature='s')}

    @dbus.service.method(PROPS, in_signature='ss', out_signature='v')
    def Get(self, interface, key):
        try:
            return self.GetAll(interface)[key]
        except KeyError:
            raise dbus.exceptions.DBusException('No property', name=PROPS+'.UnknownProperty')


def run():
    if os.getuid() == 0 or os.environ.get('XDG_SESSION_DESKTOP') != 'plyra-mobile':
        return 2
    DBusGMainLoop(set_as_default=True)
    channel = dbus.SessionBus()
    registry = Registry(channel)
    if channel.request_name(API, dbus.bus.NAME_FLAG_DO_NOT_QUEUE) != dbus.bus.REQUEST_NAME_REPLY_PRIMARY_OWNER:
        return 0
    registry.StatusNotifierHostRegistered()
    GLib.MainLoop().run()
    return 0


if __name__ == '__main__':
    sys.exit(run())

# FVPROV1 4153 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5ZTIxNGJhNzFhZmJmMGVjMGNhMmZkNDA5MmVlN2EzYTI3YTU2ZmFlYWY1YzE0MjYwY2MxODg3N2E1MGFhYTYxIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kZXNrdG9wLXNlc3Npb24vdHJheS5weSJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjJlOTcxMWRkMTQxZjcyNzEwY2VlZTAzNjdjYjA4MDNkYjI1YzU5NTQ1NGFkMTk3ZDFiMjUyMDU0NDY5MTgwYzJmZTEzZTY3ZmZhMjNhMWQ1ZTIzMzIyMjBmMTBhM2MwNzMwZGQ5YTRmZjkzN2ViOGY3ZDlhYTVlOGMxYmZhZjAwIn1dfV0= FVPROV1-END
