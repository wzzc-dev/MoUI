#!/usr/bin/env python3
"""Minimal org.kde.StatusNotifierWatcher for the Linux tray smoke.

The smoke only needs the registration half of the watcher protocol. It owns the
watcher name on the isolated dbus-run-session bus, accepts the native fixture's
RegisterStatusNotifierItem call, and logs the sender plus item path so the shell
driver can address the fixture's private D-Bus objects.
"""

from __future__ import annotations

import sys

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")

from gi.repository import Gio, GLib  # noqa: E402


WATCHER_NAME = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
WATCHER_INTERFACE = "org.kde.StatusNotifierWatcher"

WATCHER_XML = """
<node>
  <interface name="org.kde.StatusNotifierWatcher">
    <method name="RegisterStatusNotifierItem">
      <arg name="service" type="s" direction="in"/>
    </method>
    <method name="RegisterStatusNotifierHost">
      <arg name="service" type="s" direction="in"/>
    </method>
    <signal name="StatusNotifierItemRegistered">
      <arg name="service" type="s"/>
    </signal>
    <signal name="StatusNotifierItemUnregistered">
      <arg name="service" type="s"/>
    </signal>
    <signal name="StatusNotifierHostRegistered"/>
    <property name="RegisteredStatusNotifierItems" type="as" access="read"/>
    <property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
    <property name="ProtocolVersion" type="i" access="read"/>
  </interface>
</node>
"""


class Watcher:
    def __init__(self) -> None:
        self.connection = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self.items: list[str] = []
        self.hosts: list[str] = []
        self.node = Gio.DBusNodeInfo.new_for_xml(WATCHER_XML)
        self.registration_id = 0

    def acquire_name(self) -> None:
        reply = self.connection.call_sync(
            "org.freedesktop.DBus",
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "RequestName",
            GLib.Variant("(su)", (WATCHER_NAME, 0)),
            GLib.VariantType.new("(u)"),
            Gio.DBusCallFlags.NONE,
            5000,
            None,
        )
        result = reply.unpack()[0]
        if result not in (1, 4):
            raise RuntimeError(f"RequestName({WATCHER_NAME}) returned {result}")

    def register(self) -> None:
        self.registration_id = self.connection.register_object(
            WATCHER_PATH,
            self.node.interfaces[0],
            self.on_method_call,
            self.on_get_property,
            None,
        )
        if self.registration_id == 0:
            raise RuntimeError("could not register StatusNotifierWatcher object")

    def on_method_call(
        self,
        _connection,
        sender,
        _object_path,
        _interface_name,
        method_name,
        parameters,
        invocation,
        _user_data=None,
    ) -> None:
        try:
            (service,) = parameters.unpack()
            if method_name == "RegisterStatusNotifierItem":
                self.items.append(service)
                print(
                    f"WATCHER_REGISTER sender={sender} item={service}",
                    flush=True,
                )
                self.connection.emit_signal(
                    None,
                    WATCHER_PATH,
                    WATCHER_INTERFACE,
                    "StatusNotifierItemRegistered",
                    GLib.Variant("(s)", (service,)),
                )
                invocation.return_value(None)
            elif method_name == "RegisterStatusNotifierHost":
                self.hosts.append(service)
                print(
                    f"WATCHER_REGISTER_HOST sender={sender} item={service}",
                    flush=True,
                )
                invocation.return_value(None)
            else:
                invocation.return_dbus_error(
                    "org.freedesktop.DBus.Error.UnknownMethod",
                    f"unknown method {method_name}",
                )
        except Exception as error:  # pragma: no cover - harness failure path
            print(f"WATCHER_METHOD_ERROR {error}", file=sys.stderr, flush=True)
            invocation.return_dbus_error(
                "org.freedesktop.DBus.Error.Failed",
                str(error),
            )

    def on_get_property(
        self,
        _connection,
        _sender,
        _object_path,
        _interface_name,
        property_name,
        _user_data=None,
    ):
        if property_name == "RegisteredStatusNotifierItems":
            return GLib.Variant("as", self.items)
        if property_name == "IsStatusNotifierHostRegistered":
            return GLib.Variant("b", bool(self.hosts))
        if property_name == "ProtocolVersion":
            return GLib.Variant("i", 0)
        return None


def main() -> int:
    watcher = Watcher()
    watcher.acquire_name()
    watcher.register()
    print("WATCHER_READY", flush=True)
    GLib.MainLoop().run()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
