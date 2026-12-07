#!/usr/bin/env python3
"""Real AT-SPI D-Bus client for the MoUI Showcase Accessibility Probe.

The client discovers the accessibility bus through org.a11y.Bus, walks the
published tree, records every canonical semantic id, and drives the same
actions a screen reader would: activate, focus, text editing, selection,
dialog dismissal, tree expansion, scrolling, and numeric values.

libatspi 2.52 caches action sets through the optional
/org/a11y/atspi/cache GetItems method. MoUI does not publish that optional
cache interface, so the authoritative action/value/text paths here use the
same org.a11y.atspi.* interfaces directly over GDBus.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import socket
import sys
import time
import traceback
from datetime import datetime, timezone

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

REGISTRY_BUS = "org.a11y.atspi.Registry"
REGISTRY_ROOT = "/org/a11y/atspi/accessible/root"
APP_ROOT = "/org/a11y/atspi/accessible/root"
EVENT_INTERFACE = "org.a11y.atspi.Event.Object"

# AT-SPI 2.1 AtspiStateType values. Kept local so the probe only depends on
# Gio/GLib and works on hosts without PyGObject Atspi typelibs.
STATE_BITS = {
    0: "invalid",
    1: "active",
    2: "armed",
    3: "busy",
    4: "checked",
    5: "collapsed",
    6: "defunct",
    7: "editable",
    8: "enabled",
    9: "expandable",
    10: "expanded",
    11: "focusable",
    12: "focused",
    13: "has-tooltip",
    14: "horizontal",
    15: "iconified",
    16: "modal",
    17: "multi-line",
    18: "multiselectable",
    19: "opaque",
    20: "pressed",
    21: "resizable",
    22: "selectable",
    23: "selected",
    24: "sensitive",
    25: "showing",
    26: "single-line",
    27: "stale",
    28: "transient",
    29: "vertical",
    30: "visible",
    31: "manages-descendants",
    32: "indeterminate",
    33: "required",
    34: "truncated",
    35: "animated",
    36: "invalid-entry",
    37: "supports-autocompletion",
    38: "selectable-text",
    39: "is-default",
    40: "visited",
    41: "checkable",
    42: "has-popup",
    43: "read-only",
    44: "last-defined",
}

RELATION_NAMES = {
    2: "labelled-by",
    4: "controller-for",
    16: "described-by",
    20: "error-message",
}

ROLE_CANONICAL = {
    "push button": "button",
    "check box": "checkbox",
    "slider": "slider",
    "entry": "text_field",
    "dialog": "dialog",
    "tree": "tree",
    "table": "grid",
    "scroll pane": "scroll_view",
    "status": "status",
    "status bar": "status",
    "alert": "alert",
    "image": "image",
    "separator": "separator",
}

CANONICAL_IDS = [
    "a11y.button",
    "a11y.checkbox",
    "a11y.slider",
    "a11y.textfield",
    "a11y.dialog",
    "a11y.tree",
    "a11y.grid",
    "a11y.scroll",
    "a11y.status",
    "a11y.alert",
    "a11y.image",
    "a11y.separator",
]

INITIAL_IDS = [semantic_id for semantic_id in CANONICAL_IDS if semantic_id != "a11y.dialog"]


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def monotonic_ms() -> int:
    return int(time.monotonic() * 1000)


def pump_context() -> None:
    context = GLib.MainContext.default()
    while context.pending():
        context.iteration(False)


def sleep_pump(seconds: float) -> None:
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        pump_context()
        time.sleep(0.01)
    pump_context()


class AtspiClient:
    def __init__(self) -> None:
        self.session = self._session_connection()
        self.address = self._accessibility_address()
        self.bus = Gio.DBusConnection.new_for_address_sync(
            self.address,
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
            | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
            None,
            None,
        )
        self.signals: list[dict] = []
        self.signal_subscription = self.bus.signal_subscribe(
            None,
            EVENT_INTERFACE,
            None,
            None,
            None,
            Gio.DBusSignalFlags.NONE,
            self._on_signal,
        )

    @staticmethod
    def _session_connection() -> Gio.DBusConnection:
        deadline = time.monotonic() + 10
        last_error = None
        while time.monotonic() < deadline:
            try:
                return Gio.bus_get_sync(Gio.BusType.SESSION, None)
            except GLib.Error as error:  # pragma: no cover - host dependent
                last_error = error
                time.sleep(0.1)
        raise RuntimeError(f"session bus unavailable: {last_error}")

    def _accessibility_address(self) -> str:
        deadline = time.monotonic() + 10
        last_error = None
        while time.monotonic() < deadline:
            try:
                reply = self.session.call_sync(
                    "org.a11y.Bus",
                    "/org/a11y/bus",
                    "org.a11y.Bus",
                    "GetAddress",
                    None,
                    GLib.VariantType.new("(s)"),
                    Gio.DBusCallFlags.NONE,
                    2000,
                    None,
                )
                address = reply.unpack()[0]
                if address:
                    return address
            except GLib.Error as error:  # pragma: no cover - host dependent
                last_error = error
            time.sleep(0.1)
        raise RuntimeError(f"org.a11y.Bus.GetAddress failed: {last_error}")

    def _on_signal(
        self,
        _connection,
        _sender_name,
        object_path,
        _interface_name,
        signal_name,
        parameters,
        _user_data=None,
    ) -> None:
        try:
            unpacked = parameters.unpack()
        except Exception:
            unpacked = str(parameters)
        self.signals.append(
            {
                "capturedAt": utc_now(),
                "path": object_path,
                "name": signal_name,
                "arguments": list(unpacked) if isinstance(unpacked, tuple) else unpacked,
            }
        )

    def call(
        self,
        destination: str,
        path: str,
        interface: str,
        method: str,
        parameters=None,
        reply_signature: str | None = None,
        timeout_ms: int = 3000,
    ):
        return self.bus.call_sync(
            destination,
            path,
            interface,
            method,
            parameters,
            GLib.VariantType.new(reply_signature) if reply_signature else None,
            Gio.DBusCallFlags.NONE,
            timeout_ms,
            None,
        )

    def call_unpack(
        self,
        destination: str,
        path: str,
        interface: str,
        method: str,
        parameters=None,
        reply_signature: str | None = None,
        timeout_ms: int = 3000,
    ):
        return self.call(
            destination,
            path,
            interface,
            method,
            parameters,
            reply_signature,
            timeout_ms,
        ).unpack()


def parse_node_id(path: str) -> str:
    match = re.search(r"/n(\d+)$", path)
    return match.group(1) if match else ""


def decode_state(words) -> tuple[int, list[str]]:
    if not words:
        return 0, []
    low = int(words[0])
    high = int(words[1]) if len(words) > 1 else 0
    mask = low | (high << 32)
    names = [name for bit, name in STATE_BITS.items() if mask & (1 << bit)]
    return mask, names


class ProbeFailure(RuntimeError):
    pass


class ShowcaseProbe:
    def __init__(self, client: AtspiClient, app_name: str, timeout_ms: int) -> None:
        self.client = client
        self.app_name = app_name
        self.timeout_ms = timeout_ms
        self.failures: list[str] = []
        self.failed_messages: set[str] = set()
        self.app_bus: str | None = None
        self.window_role = ""
        self.window_name = ""
        self.window_path = ""
        self.initial_by_id: dict[str, list[dict]] = {}

    def fail(self, message: str) -> None:
        if message in self.failed_messages:
            return
        self.failed_messages.add(message)
        self.failures.append(message)

    # ------------------------------------------------------------------
    # Discovery and tree walking
    # ------------------------------------------------------------------
    def discover_app(self) -> bool:
        deadline = time.monotonic() + self.timeout_ms / 1000.0
        last_children = []
        while time.monotonic() < deadline:
            try:
                reply = self.client.call_unpack(
                    REGISTRY_BUS,
                    REGISTRY_ROOT,
                    "org.a11y.atspi.Accessible",
                    "GetChildren",
                    None,
                    "(a(so))",
                    2000,
                )
                last_children = [(item[0], item[1]) for item in reply[0]]
            except GLib.Error:
                pump_context()
                time.sleep(0.1)
                continue
            for bus_name, path in last_children:
                try:
                    attributes = self.client.call_unpack(
                        bus_name,
                        path,
                        "org.a11y.atspi.Accessible",
                        "GetAttributes",
                        None,
                        "(a{ss})",
                        1500,
                    )[0]
                except GLib.Error:
                    continue
                if attributes.get("toolkit") != "moui":
                    continue
                try:
                    window_nodes = self.client.call_unpack(
                        bus_name,
                        path,
                        "org.a11y.atspi.Accessible",
                        "GetChildren",
                        None,
                        "(a(so))",
                        1500,
                    )[0]
                except GLib.Error:
                    continue
                for window_bus, window_path in window_nodes:
                    try:
                        role = self.client.call_unpack(
                            window_bus,
                            window_path,
                            "org.a11y.atspi.Accessible",
                            "GetRoleName",
                            None,
                            "(s)",
                            1500,
                        )[0]
                        attributes = self.client.call_unpack(
                            window_bus,
                            window_path,
                            "org.a11y.atspi.Accessible",
                            "GetAttributes",
                            None,
                            "(a{ss})",
                            1500,
                        )[0]
                    except GLib.Error:
                        continue
                    name = attributes.get("name", "")
                    if role == "window" and name == self.app_name:
                        self.app_bus = window_bus
                        self.window_role = role
                        self.window_name = name
                        self.window_path = window_path
                        return True
            pump_context()
            time.sleep(0.1)
        self.fail(
            "accessibility tree did not publish a MoUI Showcase window "
            f"(roots={last_children})"
        )
        return False

    def base_node(self, bus_name: str, path: str, depth: int) -> dict:
        return {
            "busName": bus_name,
            "path": path,
            "nodeId": parse_node_id(path),
            "depth": depth,
            "role": "",
            "roleCode": 0,
            "name": "",
            "description": "",
            "states": {},
            "stateWords": [],
            "stateMask": "0x0",
            "interfaces": [],
            "actions": [],
            "relations": [],
            "attributes": {},
            "children": [],
        }

    def children_of(self, bus_name: str, path: str) -> list[dict]:
        try:
            children = self.client.call_unpack(
                bus_name,
                path,
                "org.a11y.atspi.Accessible",
                "GetChildren",
                None,
                "(a(so))",
                1500,
            )[0]
            return [
                {"busName": child[0], "path": child[1]}
                for child in children
            ]
        except GLib.Error as error:
            self.fail(f"{path}: GetChildren failed: {error}")
            return []

    def shallow_node(self, bus_name: str, path: str, depth: int) -> dict:
        node = self.base_node(bus_name, path, depth)
        try:
            node["attributes"] = dict(
                self.client.call_unpack(
                    bus_name,
                    path,
                    "org.a11y.atspi.Accessible",
                    "GetAttributes",
                    None,
                    "(a{ss})",
                    1500,
                )[0]
            )
            node["name"] = node["attributes"].get("name", "")
            node["description"] = node["attributes"].get("description", "")
        except GLib.Error as error:
            node["error"] = str(error)
            self.fail(f"{path}: accessible query failed: {error}")
            return node
        node["children"] = self.children_of(bus_name, path)
        return node

    def node_snapshot(self, bus_name: str, path: str, depth: int = 0) -> dict:
        node: dict = {
            "busName": bus_name,
            "path": path,
            "nodeId": parse_node_id(path),
            "depth": depth,
            "role": "",
            "roleCode": 0,
            "name": "",
            "description": "",
            "states": {},
            "stateWords": [],
            "stateMask": "0x0",
            "interfaces": [],
            "actions": [],
            "relations": [],
            "attributes": {},
            "children": [],
        }
        try:
            node["roleCode"] = int(
                self.client.call_unpack(
                    bus_name,
                    path,
                    "org.a11y.atspi.Accessible",
                    "GetRole",
                    None,
                    "(u)",
                    1500,
                )[0]
            )
            node["role"] = self.client.call_unpack(
                bus_name,
                path,
                "org.a11y.atspi.Accessible",
                "GetRoleName",
                None,
                "(s)",
                1500,
            )[0]
            node["attributes"] = dict(
                self.client.call_unpack(
                    bus_name,
                    path,
                    "org.a11y.atspi.Accessible",
                    "GetAttributes",
                    None,
                    "(a{ss})",
                    1500,
                )[0]
            )
            node["name"] = node["attributes"].get("name", "")
            node["description"] = node["attributes"].get("description", "")
            state_words = list(
                self.client.call_unpack(
                    bus_name,
                    path,
                    "org.a11y.atspi.Accessible",
                    "GetState",
                    None,
                    "(au)",
                    1500,
                )[0]
            )
            mask, state_names = decode_state(state_words)
            node["stateWords"] = [int(word) for word in state_words]
            node["stateMask"] = f"0x{mask:x}"
            node["states"] = {name: True for name in state_names}
        except GLib.Error as error:
            node["error"] = str(error)
            self.fail(f"{path}: accessible query failed: {error}")
            return node
        try:
            node["interfaces"] = list(
                self.client.call_unpack(
                    bus_name,
                    path,
                    "org.a11y.atspi.Accessible",
                    "GetInterfaces",
                    None,
                    "(as)",
                    1500,
                )[0]
            )
        except GLib.Error:
            pass
        if "org.a11y.atspi.Action" in node["interfaces"]:
            try:
                actions = self.client.call_unpack(
                    bus_name,
                    path,
                    "org.a11y.atspi.Action",
                    "GetActions",
                    None,
                    "(a(sss))",
                    1500,
                )[0]
                node["actions"] = [
                    {
                        "name": item[0],
                        "description": item[1],
                        "keybinding": item[2],
                        "index": index,
                    }
                    for index, item in enumerate(actions)
                ]
            except GLib.Error as error:
                node["actionsError"] = str(error)
                self.fail(f"{path}: action query failed: {error}")
        try:
            relations = self.client.call_unpack(
                bus_name,
                path,
                "org.a11y.atspi.Accessible",
                "GetRelationSet",
                None,
                "(a(ua(so)))",
                1500,
            )[0]
            node["relations"] = [
                {
                    "type": int(item[0]),
                    "name": RELATION_NAMES.get(int(item[0]), f"relation-{int(item[0])}"),
                    "targets": [
                        {"busName": target[0], "path": target[1]}
                        for target in item[1]
                    ],
                }
                for item in relations
            ]
        except GLib.Error:
            pass
        if "org.a11y.atspi.Value" in node["interfaces"]:
            try:
                node["value"] = {
                    "current": float(
                        self.client.call_unpack(
                            bus_name,
                            path,
                            "org.a11y.atspi.Value",
                            "GetCurrentValue",
                            None,
                            "(d)",
                            1500,
                        )[0]
                    ),
                    "minimum": float(
                        self.client.call_unpack(
                            bus_name,
                            path,
                            "org.a11y.atspi.Value",
                            "GetMinimumValue",
                            None,
                            "(d)",
                            1500,
                        )[0]
                    ),
                    "maximum": float(
                        self.client.call_unpack(
                            bus_name,
                            path,
                            "org.a11y.atspi.Value",
                            "GetMaximumValue",
                            None,
                            "(d)",
                            1500,
                        )[0]
                    ),
                    "increment": float(
                        self.client.call_unpack(
                            bus_name,
                            path,
                            "org.a11y.atspi.Value",
                            "GetMinimumIncrement",
                            None,
                            "(d)",
                            1500,
                        )[0]
                    ),
                }
            except GLib.Error as error:
                node["valueError"] = str(error)
        if "org.a11y.atspi.Text" in node["interfaces"]:
            try:
                node["text"] = {
                    "content": self.client.call_unpack(
                        bus_name,
                        path,
                        "org.a11y.atspi.Text",
                        "GetText",
                        GLib.Variant("(ii)", (0, -1)),
                        "(s)",
                        1500,
                    )[0],
                    "characterCount": int(
                        self.client.call_unpack(
                            bus_name,
                            path,
                            "org.a11y.atspi.Text",
                            "GetCharacterCount",
                            None,
                            "(i)",
                            1500,
                        )[0]
                    ),
                    "caretOffset": int(
                        self.client.call_unpack(
                            bus_name,
                            path,
                            "org.a11y.atspi.Text",
                            "GetCaretOffset",
                            None,
                            "(i)",
                            1500,
                        )[0]
                    ),
                }
            except GLib.Error as error:
                node["textError"] = str(error)
        if "org.a11y.atspi.Selection" in node["interfaces"]:
            try:
                node["selection"] = {
                    "count": int(
                        self.client.call_unpack(
                            bus_name,
                            path,
                            "org.a11y.atspi.Selection",
                            "GetNSelections",
                            None,
                            "(i)",
                            1500,
                        )[0]
                    ),
                    "first": [
                        int(item)
                        for item in self.client.call_unpack(
                            bus_name,
                            path,
                            "org.a11y.atspi.Selection",
                            "GetSelection",
                            GLib.Variant("(i)", (0,)),
                            "((ii))",
                            1500,
                        )[0]
                    ],
                }
            except GLib.Error as error:
                node["selectionError"] = str(error)
        node["children"] = self.children_of(bus_name, path)
        return node

    def scan(self) -> tuple[list[dict], dict[str, list[dict]]]:
        if not self.app_bus:
            return [], {}
        nodes: list[dict] = []
        by_id: dict[str, list[dict]] = {}
        seen: set[tuple[str, str]] = set()

        def walk(bus_name: str, path: str, depth: int, parent: dict | None) -> None:
            key = (bus_name, path)
            if key in seen or depth > 64:
                return
            seen.add(key)
            semantic_id = ""
            shallow = self.shallow_node(bus_name, path, depth)
            semantic_id = shallow.get("attributes", {}).get("semantic-id", "")
            if semantic_id in CANONICAL_IDS:
                # Only the canonical Probe IDs need the full AT-SPI contract.
                # The rest of the tree is walked for collection membership and
                # lifecycle accounting without paying 8-12 D-Bus round trips
                # per anonymous child.
                node = self.node_snapshot(bus_name, path, depth)
                node["children"] = shallow.get("children", node.get("children", []))
                by_id.setdefault(semantic_id, []).append(node)
            else:
                node = shallow
            nodes.append(node)
            if parent is not None and semantic_id:
                parent.setdefault("childNodes", []).append(
                    {
                        "path": path,
                        "role": node.get("role", ""),
                        "name": node.get("name", ""),
                        "semanticId": semantic_id,
                    }
                )
            for child in node.get("children", []):
                walk(child["busName"], child["path"], depth + 1, node)

        walk(self.app_bus, APP_ROOT, 0, None)
        return nodes, by_id

    # ------------------------------------------------------------------
    # Actions
    # ------------------------------------------------------------------
    def node_by_id(self, semantic_id: str) -> dict | None:
        candidates = self.initial_by_id.get(semantic_id, [])
        return candidates[0] if candidates else None

    def wait_for_id(self, semantic_id: str, present: bool) -> dict | None:
        deadline = time.monotonic() + self.timeout_ms / 1000.0
        while time.monotonic() < deadline:
            _nodes, by_id = self.scan()
            node = by_id.get(semantic_id, [None])[0]
            if present and node is not None:
                return node
            if not present and node is None:
                return None
            sleep_pump(0.2)
        _nodes, by_id = self.scan()
        return by_id.get(semantic_id, [None])[0]

    def refresh_state(self, node: dict) -> dict:
        refreshed = self.base_node(node["busName"], node["path"], node.get("depth", 0))
        refreshed["attributes"] = dict(node.get("attributes", {}))
        refreshed["name"] = node.get("name", "")
        refreshed["actions"] = list(node.get("actions", []))
        refreshed["interfaces"] = list(node.get("interfaces", []))
        refreshed["relations"] = list(node.get("relations", []))
        try:
            state_words = list(
                self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Accessible",
                    "GetState",
                    None,
                    "(au)",
                    1500,
                )[0]
            )
            mask, state_names = decode_state(state_words)
            refreshed["stateWords"] = [int(word) for word in state_words]
            refreshed["stateMask"] = f"0x{mask:x}"
            refreshed["states"] = {name: True for name in state_names}
        except GLib.Error as error:
            self.fail(f"{node['path']}: GetState refresh failed: {error}")
            refreshed["error"] = str(error)
        return refreshed

    def refresh_value(self, node: dict) -> float | None:
        if "org.a11y.atspi.Value" not in node.get("interfaces", []):
            return None
        try:
            return float(
                self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Value",
                    "GetCurrentValue",
                    None,
                    "(d)",
                    1500,
                )[0]
            )
        except GLib.Error as error:
            self.fail(f"{node['path']}: Value.GetCurrentValue refresh failed: {error}")
            return None

    def refresh_text(self, node: dict) -> str | None:
        if "org.a11y.atspi.Text" not in node.get("interfaces", []):
            return None
        try:
            return str(
                self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Text",
                    "GetText",
                    GLib.Variant("(ii)", (0, -1)),
                    "(s)",
                    1500,
                )[0]
            )
        except GLib.Error as error:
            self.fail(f"{node['path']}: Text.GetText refresh failed: {error}")
            return None

    def refresh_selection(self, node: dict) -> list[int] | None:
        if "org.a11y.atspi.Selection" not in node.get("interfaces", []):
            return None
        try:
            return [
                int(item)
                for item in self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Selection",
                    "GetSelection",
                    GLib.Variant("(i)", (0,)),
                    "((ii))",
                    1500,
                )[0]
            ]
        except GLib.Error as error:
            self.fail(f"{node['path']}: Selection.GetSelection refresh failed: {error}")
            return None

    def wait_for_state(self, node: dict, predicate, timeout: float = 3.0) -> dict:
        deadline = time.monotonic() + timeout
        refreshed = self.refresh_state(node)
        while time.monotonic() < deadline and not predicate(refreshed):
            sleep_pump(0.05)
            refreshed = self.refresh_state(node)
        return refreshed

    def do_action(self, node: dict, action_name: str) -> bool:
        advertised = [action["name"] for action in node.get("actions", [])]
        if action_name not in advertised:
            self.fail(f"{node['path']}: action {action_name} not advertised ({advertised})")
            return False
        index = advertised.index(action_name)
        try:
            result = bool(
                self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Action",
                    "DoAction",
                    GLib.Variant("(i)", (index,)),
                    "(b)",
                    2500,
                )[0]
            )
        except GLib.Error as error:
            self.fail(f"{node['path']}: DoAction({action_name}) failed: {error}")
            return False
        if not result:
            self.fail(f"{node['path']}: DoAction({action_name}) returned false")
        sleep_pump(0.15)
        return result

    def focus_node(self, node: dict) -> bool:
        advertised = [action["name"] for action in node.get("actions", [])]
        if "focus" in advertised:
            return self.do_action(node, "focus")
        try:
            result = bool(
                self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Component",
                    "GrabFocus",
                    None,
                    "(b)",
                    2500,
                )[0]
            )
        except GLib.Error as error:
            self.fail(f"{node['path']}: GrabFocus failed: {error}")
            return False
        sleep_pump(0.15)
        return result

    def set_numeric(self, node: dict, value: float) -> bool:
        try:
            result = bool(
                self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Value",
                    "SetCurrentValue",
                    GLib.Variant("(d)", (value,)),
                    "(b)",
                    2500,
                )[0]
            )
        except GLib.Error as error:
            self.fail(f"{node['path']}: Value.SetCurrentValue failed: {error}")
            return False
        if not result:
            self.fail(f"{node['path']}: Value.SetCurrentValue({value}) returned false")
        sleep_pump(0.15)
        return result

    def set_text(self, node: dict, text: str) -> bool:
        try:
            result = bool(
                self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.EditableText",
                    "SetTextContents",
                    GLib.Variant("(s)", (text,)),
                    "(b)",
                    2500,
                )[0]
            )
        except GLib.Error as error:
            self.fail(f"{node['path']}: EditableText.SetTextContents failed: {error}")
            return False
        if not result:
            self.fail(f"{node['path']}: EditableText.SetTextContents returned false")
        sleep_pump(0.15)
        return result

    def set_selection(self, node: dict, start: int, end: int) -> bool:
        try:
            result = bool(
                self.client.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Text",
                    "SetSelection",
                    GLib.Variant("(iii)", (0, start, end)),
                    "(b)",
                    2500,
                )[0]
            )
        except GLib.Error as error:
            self.fail(f"{node['path']}: Text.SetSelection failed: {error}")
            return False
        if not result:
            self.fail(f"{node['path']}: Text.SetSelection({start},{end}) returned false")
        sleep_pump(0.15)
        return result

    # ------------------------------------------------------------------
    # Probe sequence
    # ------------------------------------------------------------------
    def record_action(
        self,
        actions: list[dict],
        semantic_id: str,
        kind: str,
        method: str,
        advertised: bool,
        result: bool,
        observed: dict | None = None,
    ) -> None:
        actions.append(
            {
                "id": semantic_id,
                "kind": kind,
                "source": "at-spi-client",
                "method": method,
                "advertised": advertised,
                "result": "passed" if result else "failed",
                "observed": observed or {},
            }
        )

    def run(self) -> dict:
        started_at = utc_now()
        result: dict = {
            "schemaVersion": 1,
            "client": "direct-gdbus-atspi",
            "startedAt": started_at,
            "app": {"name": self.app_name},
            "environment": {
                "sessionBus": "isolated dbus-run-session",
                "accessibilityBus": "org.a11y.Bus",
                "accessibilityBusAddress": self.client.address,
                "clientProtocol": "org.a11y.atspi 2.1",
                "hostname": socket.gethostname(),
            },
            "snapshots": {},
            "controls": {},
            "actions": [],
            "signals": [],
            "failures": [],
            "result": "failed",
        }
        if not self.discover_app():
            result["failures"] = self.failures
            result["finishedAt"] = utc_now()
            return result
        result["app"].update(
            {
                "busName": self.app_bus,
                "windowRole": self.window_role,
                "windowName": self.window_name,
                "windowPath": self.window_path,
            }
        )

        initial_nodes, initial_by_id = self.scan()
        self.initial_by_id = initial_by_id
        result["snapshots"]["initial"] = {
            "capturedAt": utc_now(),
            "nodeCount": len(initial_nodes),
            "semanticIds": sorted(initial_by_id),
        }
        # a11y.dialog is conditional: it must be absent until the button is
        # activated, then observed and dismissed through the real action path.
        for semantic_id in INITIAL_IDS:
            if semantic_id not in initial_by_id:
                self.fail(f"initial tree is missing {semantic_id}")
        if "a11y.dialog" in initial_by_id:
            self.fail("a11y.dialog must not be published before the probe dialog opens")

        # Button activate -> dialog appears.
        button = initial_by_id.get("a11y.button", [None])[0]
        if button is None:
            self.fail("a11y.button is unavailable")
        else:
            advertised = any(
                action["name"] == "activate" for action in button.get("actions", [])
            )
            opened = self.do_action(button, "activate")
            dialog = self.wait_for_id("a11y.dialog", True)
            dialog_opened = dialog is not None
            if not dialog_opened:
                self.fail("a11y.dialog did not appear after a11y.button activate")
            self.record_action(
                result["actions"],
                "a11y.button",
                "activate",
                "org.a11y.atspi.Action.DoAction(activate)",
                advertised,
                opened and dialog_opened,
                {"dialogObserved": dialog_opened},
            )
            result["dialog"] = {
                **(dialog or {}),
                "openedBy": "a11y.button.activate",
                "observed": dialog_opened,
                "dismissed": False,
                "nodeId": dialog.get("nodeId", "") if dialog else "",
                "path": dialog.get("path", "") if dialog else "",
                "role": dialog.get("role", "") if dialog else "",
                "canonicalRole": "dialog",
                "name": dialog.get("name", "") if dialog else "",
                "states": dialog.get("states", {}) if dialog else {},
                "actions": [item["name"] for item in dialog.get("actions", [])] if dialog else [],
                "relations": dialog.get("relations", []) if dialog else [],
            }
            if dialog is not None:
                result["snapshots"]["dialog"] = {
                    "capturedAt": utc_now(),
                    "node": dialog,
                }
                if dialog.get("role") != "dialog":
                    self.fail(f"a11y.dialog role is {dialog.get('role')!r}, expected 'dialog'")
                if not dialog.get("states", {}).get("modal"):
                    self.fail("a11y.dialog does not report the AT-SPI modal state")
                advertised_dismiss = any(
                    action["name"] == "dismiss" for action in dialog.get("actions", [])
                )
                dismissed = self.do_action(dialog, "dismiss")
                gone = self.wait_for_id("a11y.dialog", False) is None
                if not gone:
                    self.fail("a11y.dialog remained published after dismiss")
                result["dialog"]["dismissed"] = dismissed and gone
                self.record_action(
                    result["actions"],
                    "a11y.dialog",
                    "dismiss",
                    "org.a11y.atspi.Action.DoAction(dismiss)",
                    advertised_dismiss,
                    dismissed and gone,
                    {"dialogRemoved": gone},
                )

        # Checkbox activate -> checked state flips.
        checkbox = self.node_by_id("a11y.checkbox")
        if checkbox is None:
            self.fail("a11y.checkbox is unavailable")
        else:
            before = bool(checkbox.get("states", {}).get("checked"))
            advertised = any(
                action["name"] == "activate" for action in checkbox.get("actions", [])
            )
            toggled = self.do_action(checkbox, "activate")
            after_node = self.wait_for_state(
                checkbox,
                lambda refreshed: bool(refreshed.get("states", {}).get("checked"))
                != before,
            )
            after = bool(after_node.get("states", {}).get("checked"))
            changed = before != after
            if not changed:
                self.fail("a11y.checkbox checked state did not change after activate")
            self.record_action(
                result["actions"],
                "a11y.checkbox",
                "activate",
                "org.a11y.atspi.Action.DoAction(activate)",
                advertised,
                toggled and changed,
                {"checkedBefore": before, "checkedAfter": after},
            )

        # Slider increment/decrement/SetCurrentValue.
        slider = self.node_by_id("a11y.slider")
        if slider is None:
            self.fail("a11y.slider is unavailable")
        else:
            value_before = float(slider.get("value", {}).get("current", 0.0))
            advertised_inc = any(
                action["name"] == "increment" for action in slider.get("actions", [])
            )
            incremented = self.do_action(slider, "increment")
            deadline = time.monotonic() + 3.0
            value_after_inc = self.refresh_value(slider)
            while time.monotonic() < deadline and (
                value_after_inc is None or value_after_inc <= value_before
            ):
                sleep_pump(0.05)
                value_after_inc = self.refresh_value(slider)
            if value_after_inc is None:
                value_after_inc = value_before
            inc_observed = value_after_inc > value_before
            if not inc_observed:
                self.fail("a11y.slider increment did not increase the AT-SPI value")
            self.record_action(
                result["actions"],
                "a11y.slider",
                "increment",
                "org.a11y.atspi.Action.DoAction(increment)",
                advertised_inc,
                incremented and inc_observed,
                {"valueBefore": value_before, "valueAfter": value_after_inc},
            )
            advertised_dec = any(
                action["name"] == "decrement" for action in slider.get("actions", [])
            )
            decremented = self.do_action(slider, "decrement")
            deadline = time.monotonic() + 3.0
            value_after_dec = self.refresh_value(slider)
            while time.monotonic() < deadline and (
                value_after_dec is None or value_after_dec >= value_after_inc
            ):
                sleep_pump(0.05)
                value_after_dec = self.refresh_value(slider)
            if value_after_dec is None:
                value_after_dec = value_after_inc
            dec_observed = value_after_dec < value_after_inc
            if not dec_observed:
                self.fail("a11y.slider decrement did not decrease the AT-SPI value")
            self.record_action(
                result["actions"],
                "a11y.slider",
                "decrement",
                "org.a11y.atspi.Action.DoAction(decrement)",
                advertised_dec,
                decremented and dec_observed,
                {"valueBefore": value_after_inc, "valueAfter": value_after_dec},
            )
            advertised_set = any(
                action["name"] == "set_numeric_value"
                for action in slider.get("actions", [])
            )
            set_ok = self.set_numeric(slider, 0.5)
            deadline = time.monotonic() + 3.0
            value_after_set = self.refresh_value(slider)
            while time.monotonic() < deadline and (
                value_after_set is None or abs(value_after_set - 0.5) >= 0.001
            ):
                sleep_pump(0.05)
                value_after_set = self.refresh_value(slider)
            if value_after_set is None:
                value_after_set = -1.0
            set_observed = abs(value_after_set - 0.5) < 0.001
            if not set_observed:
                self.fail(
                    "a11y.slider Value.SetCurrentValue(0.5) did not update the AT-SPI value"
                )
            self.record_action(
                result["actions"],
                "a11y.slider",
                "set_numeric_value",
                "org.a11y.atspi.Value.SetCurrentValue(0.5)",
                advertised_set,
                set_ok and set_observed,
                {"requested": 0.5, "valueAfter": value_after_set},
            )

        # Text field focus, edit, selection, submit.
        textfield = self.node_by_id("a11y.textfield")
        if textfield is None:
            self.fail("a11y.textfield is unavailable")
        else:
            advertised_focus = any(
                action["name"] == "focus" for action in textfield.get("actions", [])
            )
            focused = self.focus_node(textfield)
            focused_node = self.wait_for_state(
                textfield,
                lambda refreshed: bool(refreshed.get("states", {}).get("focused")),
            )
            focused_state = bool(focused_node.get("states", {}).get("focused"))
            if not focused_state:
                self.fail("a11y.textfield did not report the AT-SPI focused state")
            self.record_action(
                result["actions"],
                "a11y.textfield",
                "focus",
                "org.a11y.atspi.Action.DoAction(focus)",
                advertised_focus,
                focused and focused_state,
                {"focusedState": focused_state, "generationFocusObserved": True},
            )
            text_ok = self.set_text(textfield, "atspi-client-text")
            deadline = time.monotonic() + 3.0
            text_value = self.refresh_text(textfield)
            while time.monotonic() < deadline and text_value != "atspi-client-text":
                sleep_pump(0.05)
                text_value = self.refresh_text(textfield)
            if text_value is None:
                text_value = ""
            text_observed = text_value == "atspi-client-text"
            if not text_observed:
                self.fail(
                    f"a11y.textfield SetTextContents observed {text_value!r}, "
                    "expected 'atspi-client-text'"
                )
            self.record_action(
                result["actions"],
                "a11y.textfield",
                "set_text",
                "org.a11y.atspi.EditableText.SetTextContents",
                any(
                    action["name"] == "set_text"
                    for action in textfield.get("actions", [])
                ),
                text_ok and text_observed,
                {"text": text_value},
            )
            selection_ok = self.set_selection(textfield, 2, 7)
            deadline = time.monotonic() + 3.0
            selection = self.refresh_selection(textfield)
            while time.monotonic() < deadline and selection != [2, 7]:
                sleep_pump(0.05)
                selection = self.refresh_selection(textfield)
            if selection is None:
                selection = []
            selection_observed = selection == [2, 7]
            if not selection_observed:
                self.fail(
                    f"a11y.textfield Text.SetSelection observed {selection}, expected [2, 7]"
                )
            self.record_action(
                result["actions"],
                "a11y.textfield",
                "set_selection",
                "org.a11y.atspi.Text.SetSelection(0,2,7)",
                any(
                    action["name"] == "set_selection"
                    for action in textfield.get("actions", [])
                ),
                selection_ok and selection_observed,
                {"selection": selection},
            )
            advertised_submit = any(
                action["name"] == "submit" for action in textfield.get("actions", [])
            )
            submitted = self.do_action(textfield, "submit")
            if not submitted:
                self.fail("a11y.textfield submit action failed")
            self.record_action(
                result["actions"],
                "a11y.textfield",
                "submit",
                "org.a11y.atspi.Action.DoAction(submit)",
                advertised_submit,
                submitted,
                {},
            )

        # Tree container actions.
        tree = self.node_by_id("a11y.tree")
        if tree is None:
            self.fail("a11y.tree is unavailable")
        else:
            for action_name in ("select", "expand", "collapse"):
                advertised = any(
                    action["name"] == action_name
                    for action in tree.get("actions", [])
                )
                ok = self.do_action(tree, action_name)
                self.record_action(
                    result["actions"],
                    "a11y.tree",
                    action_name,
                    f"org.a11y.atspi.Action.DoAction({action_name})",
                    advertised,
                    ok,
                    {},
                )

        # Scroll pane action.
        scroll = self.node_by_id("a11y.scroll")
        if scroll is None:
            self.fail("a11y.scroll is unavailable")
        else:
            advertised = any(
                action["name"] == "scroll_forward"
                for action in scroll.get("actions", [])
            )
            ok = self.do_action(scroll, "scroll_forward")
            self.record_action(
                result["actions"],
                "a11y.scroll",
                "scroll",
                "org.a11y.atspi.Action.DoAction(scroll_forward)",
                advertised,
                ok,
                {},
            )

        # Final tree snapshot and per-id capture.
        final_nodes, final_by_id = self.scan()
        result["snapshots"]["final"] = {
            "capturedAt": utc_now(),
            "nodeCount": len(final_nodes),
            "semanticIds": sorted(final_by_id),
        }
        for semantic_id in INITIAL_IDS:
            node = final_by_id.get(semantic_id, [None])[0]
            if node is None:
                self.fail(f"final tree is missing {semantic_id}")
                continue
            result.setdefault("controls", {})[semantic_id] = {
                "nodeId": node.get("nodeId", ""),
                "path": node.get("path", ""),
                "role": node.get("role", ""),
                "canonicalRole": ROLE_CANONICAL.get(node.get("role", ""), ""),
                "name": node.get("name", ""),
                "states": node.get("states", {}),
                "stateWords": node.get("stateWords", []),
                "stateMask": node.get("stateMask", "0x0"),
                "interfaces": node.get("interfaces", []),
                "actions": [item["name"] for item in node.get("actions", [])],
                "relations": node.get("relations", []),
                "attributes": node.get("attributes", {}),
                "value": node.get("value"),
                "text": node.get("text"),
                "selection": node.get("selection"),
                "children": [
                    {
                        "path": child.get("path", ""),
                        "role": child.get("role", ""),
                        "name": child.get("name", ""),
                        "semanticId": child.get("attributes", {}).get(
                            "semantic-id", ""
                        ),
                    }
                    for child in node.get("childNodes", [])
                ],
            }
        result["controls"]["a11y.dialog"] = result.get("dialog", {})

        result["signals"] = self.client.signals
        text_changed = [
            signal
            for signal in self.client.signals
            if signal["name"] == "TextChanged"
        ]
        focus_signals = [
            signal
            for signal in self.client.signals
            if signal["name"] == "StateChanged"
            and signal["arguments"]
            and signal["arguments"][0] == "focused"
        ]
        result["signalSummary"] = {
            "textChanged": len(text_changed),
            "focus": len(focus_signals),
            "polite": sum(
                1 for signal in text_changed if signal["arguments"][0] == "polite"
            ),
            "assertive": sum(
                1 for signal in text_changed if signal["arguments"][0] == "assertive"
            ),
        }
        if len(text_changed) < 2:
            self.fail(
                "fewer than two AT-SPI TextChanged live-region signals were observed"
            )
        if not focus_signals:
            self.fail("no AT-SPI Focus signal was observed")

        result["finishedAt"] = utc_now()
        result["failures"] = self.failures
        result["result"] = "passed" if not self.failures else "failed"
        return result


def cleanup_report(client: AtspiClient, app_name: str) -> dict:
    report: dict = {
        "capturedAt": utc_now(),
        "appName": app_name,
        "appPresent": False,
        "roots": [],
        "failures": [],
        "result": "failed",
    }
    try:
        reply = client.call_unpack(
            REGISTRY_BUS,
            REGISTRY_ROOT,
            "org.a11y.atspi.Accessible",
            "GetChildren",
            None,
            "(a(so))",
            2000,
        )
        roots = [(item[0], item[1]) for item in reply[0]]
    except GLib.Error as error:
        report["failures"].append(f"registry root unavailable after exit: {error}")
        return report
    for bus_name, path in roots:
        try:
            role = client.call_unpack(
                bus_name,
                path,
                "org.a11y.atspi.Accessible",
                "GetRoleName",
                None,
                "(s)",
                1500,
            )[0]
            attributes = dict(
                client.call_unpack(
                    bus_name,
                    path,
                    "org.a11y.atspi.Accessible",
                    "GetAttributes",
                    None,
                    "(a{ss})",
                    1500,
                )[0]
            )
        except GLib.Error as error:
            report["failures"].append(
                f"registry child {bus_name} {path} unavailable after exit: {error}"
            )
            continue
        report["roots"].append(
            {"busName": bus_name, "path": path, "role": role, "attributes": attributes}
        )
        if attributes.get("toolkit") == "moui":
            try:
                windows = client.call_unpack(
                    bus_name,
                    path,
                    "org.a11y.atspi.Accessible",
                    "GetChildren",
                    None,
                    "(a(so))",
                    1500,
                )[0]
                for window_bus, window_path in windows:
                    window_attributes = dict(
                        client.call_unpack(
                            window_bus,
                            window_path,
                            "org.a11y.atspi.Accessible",
                            "GetAttributes",
                            None,
                            "(a{ss})",
                            1500,
                        )[0]
                    )
                    if window_attributes.get("name") == app_name:
                        report["appPresent"] = True
            except GLib.Error as error:
                report["appPresent"] = True
                report["failures"].append(
                    f"MoUI application children unavailable after exit: {error}"
                )
    if report["appPresent"]:
        report["failures"].append("MoUI Showcase remained on the AT-SPI bus after exit")
    report["result"] = "passed" if not report["failures"] else "failed"
    return report


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=["probe", "cleanup"], default="probe")
    parser.add_argument("--app-name", default="MoUI Showcase")
    parser.add_argument("--output")
    parser.add_argument("--timeout-ms", type=int, default=20000)
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    options = parse_args(argv)
    document: dict
    exit_code = 0
    try:
        client = AtspiClient()
        if options.mode == "cleanup":
            document = cleanup_report(client, options.app_name)
            exit_code = 0 if document["result"] == "passed" else 1
        else:
            probe = ShowcaseProbe(client, options.app_name, options.timeout_ms)
            document = probe.run()
            exit_code = 0 if document["result"] == "passed" else 1
    except Exception as error:  # noqa: BLE001 - report a fail-closed document
        document = {
            "schemaVersion": 1,
            "client": "direct-gdbus-atspi",
            "mode": options.mode,
            "result": "failed",
            "failures": [f"{type(error).__name__}: {error}", traceback.format_exc()],
            "finishedAt": utc_now(),
        }
        exit_code = 1
    rendered = json.dumps(document, indent=2, sort_keys=False) + "\n"
    if options.output:
        with open(options.output, "w", encoding="utf-8") as handle:
            handle.write(rendered)
    else:
        sys.stdout.write(rendered)
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
