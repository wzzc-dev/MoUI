#!/usr/bin/env python3
"""Focused AT-SPI L2 client for the Linux CSD titlebar controls.

The normal accessibility Probe validates the committed runtime semantics tree.
This client validates the synthetic host-chrome subtree instead: stable node
IDs, names, roles, frames, and real AT-SPI activation through to observable
window-state changes and close.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import socket
import sys
import time
import traceback
from datetime import datetime, timezone
from pathlib import Path

import gi

gi.require_version("GLib", "2.0")
from gi.repository import GLib  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parent.parent
PROBE_MODULE_PATH = REPO_ROOT / "scripts" / "linux-accessibility-probe.py"

spec = importlib.util.spec_from_file_location(
    "moui_linux_accessibility_probe", PROBE_MODULE_PATH
)
if spec is None or spec.loader is None:
    raise RuntimeError(f"unable to load {PROBE_MODULE_PATH}")
probe_module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe_module)

AtspiClient = probe_module.AtspiClient
decode_state = probe_module.decode_state
sleep_pump = probe_module.sleep_pump

REGISTRY_BUS = "org.a11y.atspi.Registry"
REGISTRY_ROOT = "/org/a11y/atspi/accessible/root"

CONTAINER_ID = "18446744073709551360"
CLOSE_ID = "18446744073709551361"
MINIMIZE_ID = "18446744073709551362"
MAXIMIZE_ID = "18446744073709551363"

CONTAINER_SEMANTIC_ID = "moui.linux.titlebar.controls"
CLOSE_SEMANTIC_ID = "moui.linux.titlebar.close"
MINIMIZE_SEMANTIC_ID = "moui.linux.titlebar.minimize"
MAXIMIZE_SEMANTIC_ID = "moui.linux.titlebar.maximize"

EXPECTED_CHILDREN = [
    (CLOSE_ID, CLOSE_SEMANTIC_ID, "Close", 0),
    (MAXIMIZE_ID, MAXIMIZE_SEMANTIC_ID, "Maximize", 1),
    (MINIMIZE_ID, MINIMIZE_SEMANTIC_ID, "Minimize", 2),
]

SLOT_SIZE = 28
GAP = 8
EDGE_MARGIN = 8
TITLEBAR_HEIGHT = 32


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def parse_node_id(path: str) -> str:
    match = re.search(r"/n(\d+)$", path)
    return match.group(1) if match else ""


def expected_slot(container_width: int, index_from_right: int) -> tuple[int, int, int, int]:
    left = (
        container_width
        - EDGE_MARGIN
        - (index_from_right + 1) * SLOT_SIZE
        - index_from_right * GAP
    )
    return left, 0, SLOT_SIZE, TITLEBAR_HEIGHT


class TitlebarProbe:
    def __init__(self, client: AtspiClient, app_name: str, timeout_ms: int) -> None:
        self.client = client
        self.app_name = app_name
        self.timeout_ms = timeout_ms
        self.failures: list[str] = []
        self.failed_messages: set[str] = set()
        self.app_bus = ""
        self.window_path = ""
        self.window_name = ""
        self.window_role = ""

    def fail(self, message: str) -> None:
        if message in self.failed_messages:
            return
        self.failed_messages.add(message)
        self.failures.append(message)

    def equal(self, actual, expected, message: str) -> None:
        if actual != expected:
            self.fail(f"{message}: actual={actual!r} expected={expected!r}")

    def call_unpack(
        self,
        bus_name: str,
        path: str,
        interface: str,
        method: str,
        parameters=None,
        signature: str | None = None,
        timeout_ms: int = 2500,
    ):
        return self.client.call_unpack(
            bus_name,
            path,
            interface,
            method,
            parameters,
            signature,
            timeout_ms,
        )

    def attributes(self, bus_name: str, path: str) -> dict[str, str]:
        return dict(
            self.call_unpack(
                bus_name,
                path,
                "org.a11y.atspi.Accessible",
                "GetAttributes",
                None,
                "(a{ss})",
            )[0]
        )

    def children(self, bus_name: str, path: str) -> list[dict[str, str]]:
        return [
            {"busName": item[0], "path": item[1]}
            for item in self.call_unpack(
                bus_name,
                path,
                "org.a11y.atspi.Accessible",
                "GetChildren",
                None,
                "(a(so))",
            )[0]
        ]

    def role_name(self, node: dict) -> str:
        return str(
            self.call_unpack(
                node["busName"],
                node["path"],
                "org.a11y.atspi.Accessible",
                "GetRoleName",
                None,
                "(s)",
            )[0]
        )

    def role_code(self, node: dict) -> int:
        return int(
            self.call_unpack(
                node["busName"],
                node["path"],
                "org.a11y.atspi.Accessible",
                "GetRole",
                None,
                "(u)",
            )[0]
        )

    def state(self, node: dict) -> tuple[int, list[str]]:
        words = list(
            self.call_unpack(
                node["busName"],
                node["path"],
                "org.a11y.atspi.Accessible",
                "GetState",
                None,
                "(au)",
            )[0]
        )
        return decode_state(words)

    def interfaces(self, node: dict) -> list[str]:
        return list(
            self.call_unpack(
                node["busName"],
                node["path"],
                "org.a11y.atspi.Accessible",
                "GetInterfaces",
                None,
                "(as)",
            )[0]
        )

    def actions(self, node: dict) -> list[dict]:
        return [
            {"name": item[0], "description": item[1], "keybinding": item[2], "index": index}
            for index, item in enumerate(
                self.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Action",
                    "GetActions",
                    None,
                    "(a(sss))",
                )[0]
            )
        ]

    def extents(self, node: dict) -> tuple[int, int, int, int]:
        value = self.call_unpack(
            node["busName"],
            node["path"],
            "org.a11y.atspi.Component",
            "GetExtents",
            GLib.Variant("(u)", (0,)),
            "((iiii))",
        )[0]
        return tuple(int(item) for item in value)

    def discover_window(self) -> bool:
        deadline = time.monotonic() + self.timeout_ms / 1000.0
        last_roots = []
        while time.monotonic() < deadline:
            try:
                roots = [
                    {"busName": item[0], "path": item[1]}
                    for item in self.call_unpack(
                        REGISTRY_BUS,
                        REGISTRY_ROOT,
                        "org.a11y.atspi.Accessible",
                        "GetChildren",
                        None,
                        "(a(so))",
                        2000,
                    )[0]
                ]
            except Exception as error:  # noqa: BLE001 - host dependent
                last_roots = [{"error": str(error)}]
                sleep_pump(0.2)
                continue
            last_roots = roots
            for root in roots:
                try:
                    attributes = self.attributes(root["busName"], root["path"])
                    if attributes.get("toolkit") != "moui":
                        continue
                    for window in self.children(root["busName"], root["path"]):
                        role = self.role_name(window)
                        name = self.attributes(window["busName"], window["path"]).get("name", "")
                        if role == "window" and name == self.app_name:
                            self.app_bus = window["busName"]
                            self.window_path = window["path"]
                            self.window_name = name
                            self.window_role = role
                            return True
                except Exception:
                    continue
            sleep_pump(0.2)
        self.fail(
            "accessibility tree did not publish a MoUI Showcase window "
            f"(roots={last_roots})"
        )
        return False

    def window_node(self) -> dict[str, str]:
        return {"busName": self.app_bus, "path": self.window_path}

    def direct_titlebar_children(self) -> list[dict]:
        found = []
        for child in self.children(self.app_bus, self.window_path):
            attributes = self.attributes(child["busName"], child["path"])
            semantic_id = attributes.get("semantic-id", "")
            if semantic_id.startswith("moui.linux.titlebar."):
                found.append({**child, "semanticId": semantic_id})
        return found

    def wait_container(self) -> dict | None:
        deadline = time.monotonic() + self.timeout_ms / 1000.0
        while time.monotonic() < deadline:
            try:
                found = self.direct_titlebar_children()
            except Exception:
                found = []
            containers = [
                child for child in found if child["semanticId"] == CONTAINER_SEMANTIC_ID
            ]
            if containers:
                if len(containers) != 1:
                    self.fail(
                        "window root published duplicate Window controls containers: "
                        f"{len(containers)}"
                    )
                return containers[0]
            sleep_pump(0.2)
        self.fail("Window controls container was not published")
        return None

    def describe_node(self, node: dict) -> dict:
        mask, states = self.state(node)
        attributes = self.attributes(node["busName"], node["path"])
        result = {
            "busName": node["busName"],
            "path": node["path"],
            "nodeId": parse_node_id(node["path"]),
            "semanticId": attributes.get("semantic-id", ""),
            "name": attributes.get("name", ""),
            "role": self.role_name(node),
            "roleCode": self.role_code(node),
            "stateMask": f"0x{mask:x}",
            "states": states,
            "interfaces": self.interfaces(node),
            "actions": self.actions(node),
            "frame": list(self.extents(node)),
            "children": [
                {
                    "busName": child["busName"],
                    "path": child["path"],
                    "nodeId": parse_node_id(child["path"]),
                    "semanticId": self.attributes(
                        child["busName"], child["path"]
                    ).get("semantic-id", ""),
                }
                for child in self.children(node["busName"], node["path"])
            ],
        }
        return result

    def validate_button(self, node: dict, expected: tuple[str, str, str, int], container_width: int) -> dict:
        node_id, semantic_id, name, index = expected
        described = self.describe_node(node)
        self.equal(described["nodeId"], node_id, f"{semantic_id} stable node ID")
        self.equal(described["semanticId"], semantic_id, f"{semantic_id} semantic ID")
        self.equal(described["name"], name, f"{semantic_id} name")
        self.equal(described["role"], "push button", f"{semantic_id} role")
        self.equal(described["roleCode"], 43, f"{semantic_id} role code")
        self.equal(described["frame"], list(expected_slot(container_width, index)), f"{semantic_id} frame")
        self.equal(described["children"], [], f"{semantic_id} child count")
        self.equal(
            [action["name"] for action in described["actions"]],
            ["activate"],
            f"{semantic_id} actions",
        )
        for required_interface in (
            "org.a11y.atspi.Accessible",
            "org.a11y.atspi.Component",
            "org.a11y.atspi.Action",
        ):
            if required_interface not in described["interfaces"]:
                self.fail(f"{semantic_id} is missing interface {required_interface}")
        for required_state in ("enabled", "sensitive", "showing", "visible"):
            if required_state not in described["states"]:
                self.fail(f"{semantic_id} is missing state {required_state}")
        return described

    def snapshot_titlebar(
        self,
        container: dict,
        maximize_name: str | None = None,
    ) -> dict | None:
        try:
            described_container = self.describe_node(container)
        except Exception as error:  # noqa: BLE001 - report fail-closed
            self.fail(f"Window controls container query failed: {error}")
            return None
        self.equal(described_container["nodeId"], CONTAINER_ID, "container stable node ID")
        self.equal(
            described_container["semanticId"],
            CONTAINER_SEMANTIC_ID,
            "container semantic ID",
        )
        self.equal(described_container["name"], "Window controls", "container name")
        self.equal(described_container["role"], "panel", "container role")
        self.equal(described_container["roleCode"], 39, "container role code")
        if len(described_container["frame"]) != 4:
            self.fail(f"container frame is invalid: {described_container['frame']}")
            return None
        container_width = described_container["frame"][2]
        container_height = described_container["frame"][3]
        if container_width <= 0 or container_height != TITLEBAR_HEIGHT:
            self.fail(
                "container frame must have a positive width and a "
                f"{TITLEBAR_HEIGHT}px height, got {described_container['frame']}"
            )
        self.equal(
            described_container["frame"][0:2],
            [0, 0],
            "container origin",
        )
        root_extents = self.extents(self.window_node())
        if root_extents[2] > 0:
            self.equal(
                container_width,
                root_extents[2],
                "container width follows the window root width",
            )
        children = described_container["children"]
        self.equal(
            [child["semanticId"] for child in children],
            [expected[1] for expected in EXPECTED_CHILDREN],
            "container child order",
        )
        self.equal(
            [child["nodeId"] for child in children],
            [expected[0] for expected in EXPECTED_CHILDREN],
            "container child node IDs",
        )
        if maximize_name is None:
            maximize_child = next(
                (
                    child
                    for child in children
                    if child["semanticId"] == MAXIMIZE_SEMANTIC_ID
                ),
                None,
            )
            if maximize_child is None:
                self.fail("maximize/restore button is missing")
                return None
            maximize_name = self.attributes(
                maximize_child["busName"], maximize_child["path"]
            ).get("name", "")
            if maximize_name not in ("Maximize", "Restore"):
                self.fail(
                    "maximize/restore button has an unexpected initial name "
                    f"{maximize_name!r}"
                )
        buttons = []
        for expected, child in zip(EXPECTED_CHILDREN, children, strict=True):
            effective = expected
            if expected[1] == MAXIMIZE_SEMANTIC_ID:
                effective = (expected[0], expected[1], maximize_name, expected[3])
            buttons.append(self.validate_button(child, effective, container_width))
        direct = self.direct_titlebar_children()
        self.equal(
            len([child for child in direct if child["semanticId"] == CONTAINER_SEMANTIC_ID]),
            1,
            "exactly one synthetic titlebar container is linked to the window root",
        )
        return {
            "capturedAt": utc_now(),
            "rootFrame": list(root_extents),
            "container": described_container,
            "buttons": buttons,
        }

    def activate(self, node: dict, button_name: str) -> bool:
        try:
            advertised = self.actions(node)
        except Exception as error:  # noqa: BLE001 - report fail-closed
            self.fail(f"{button_name}: Action.GetActions failed: {error}")
            return False
        names = [action["name"] for action in advertised]
        if "activate" not in names:
            self.fail(f"{button_name}: activate is not advertised ({names})")
            return False
        index = names.index("activate")
        try:
            accepted = bool(
                self.call_unpack(
                    node["busName"],
                    node["path"],
                    "org.a11y.atspi.Action",
                    "DoAction",
                    GLib.Variant("(i)", (index,)),
                    "(b)",
                    3000,
                )[0]
            )
        except Exception as error:  # noqa: BLE001 - report fail-closed
            self.fail(f"{button_name}: Action.DoAction(activate) failed: {error}")
            return False
        if not accepted:
            self.fail(f"{button_name}: Action.DoAction(activate) returned false")
        return accepted

    def wait_name(self, node: dict, expected: str) -> str:
        deadline = time.monotonic() + 8.0
        current = ""
        while time.monotonic() < deadline:
            try:
                current = self.attributes(node["busName"], node["path"]).get("name", "")
            except Exception:
                current = ""
            if current == expected:
                return current
            sleep_pump(0.1)
        self.fail(
            f"{node['path']}: name did not become {expected!r}; last value {current!r}"
        )
        return current

    def wait_root_iconified(self) -> bool:
        deadline = time.monotonic() + 8.0
        while time.monotonic() < deadline:
            try:
                _mask, states = self.state(self.window_node())
            except Exception:
                states = []
            if "iconified" in states:
                return True
            sleep_pump(0.1)
        self.fail("window root did not report AT-SPI ICONIFIED after minimize")
        return False

    def wait_app_gone(self) -> bool:
        deadline = time.monotonic() + 10.0
        while time.monotonic() < deadline:
            try:
                roots = self.call_unpack(
                    REGISTRY_BUS,
                    REGISTRY_ROOT,
                    "org.a11y.atspi.Accessible",
                    "GetChildren",
                    None,
                    "(a(so))",
                    2000,
                )[0]
                buses = {item[0] for item in roots}
                if self.app_bus not in buses:
                    return True
            except Exception:
                return True
            sleep_pump(0.15)
        self.fail("MoUI Showcase remained on the AT-SPI bus after close")
        return False

    def find_button(self, snapshot: dict, semantic_id: str) -> dict | None:
        for button in snapshot["buttons"]:
            if button["semanticId"] == semantic_id:
                return {"busName": button["busName"], "path": button["path"]}
        self.fail(f"synthetic button {semantic_id} is missing")
        return None

    def run(self) -> dict:
        document: dict = {
            "schemaVersion": 1,
            "client": "direct-gdbus-atspi",
            "mode": "linux-csd-titlebar",
            "startedAt": utc_now(),
            "app": {"name": self.app_name},
            "environment": {
                "sessionBus": "isolated dbus-run-session",
                "accessibilityBus": "org.a11y.Bus",
                "accessibilityBusAddress": self.client.address,
                "clientProtocol": "org.a11y.atspi 2.1",
                "hostname": socket.gethostname(),
            },
            "snapshots": {},
            "actions": [],
            "failures": [],
            "unverifiedCapabilities": [
                "screen-reader L3 navigation and spoken output",
                "physical desktop session",
                "keyboard-only titlebar traversal",
                "libatspi action cache",
            ],
            "result": "failed",
        }
        if not self.discover_window():
            document["failures"] = self.failures
            document["finishedAt"] = utc_now()
            return document
        document["app"].update(
            {
                "busName": self.app_bus,
                "windowRole": self.window_role,
                "windowName": self.window_name,
                "windowPath": self.window_path,
            }
        )

        container = self.wait_container()
        if container is None:
            document["failures"] = self.failures
            document["finishedAt"] = utc_now()
            return document
        initial = self.snapshot_titlebar(container)
        if initial is None:
            document["failures"] = self.failures
            document["finishedAt"] = utc_now()
            return document
        document["snapshots"]["initial"] = initial

        maximize = self.find_button(initial, MAXIMIZE_SEMANTIC_ID)
        close = self.find_button(initial, CLOSE_SEMANTIC_ID)
        minimize = self.find_button(initial, MINIMIZE_SEMANTIC_ID)
        if maximize is None or close is None or minimize is None:
            document["failures"] = self.failures
            document["finishedAt"] = utc_now()
            return document

        first_name = initial["buttons"][1]["name"]
        toggle_sequence = [
            ("maximize", "Restore"),
            ("restore", "Maximize"),
        ]
        if first_name == "Restore":
            toggle_sequence = [
                ("restore", "Maximize"),
                ("maximize", "Restore"),
            ]
        elif first_name != "Maximize":
            self.fail(f"unexpected initial maximize/restore label {first_name!r}")
            toggle_sequence = []
        for action_name, expected_name in toggle_sequence:
            before = self.attributes(
                maximize["busName"], maximize["path"]
            ).get("name", "")
            if not self.activate(maximize, action_name):
                continue
            after = self.wait_name(maximize, expected_name)
            document["actions"].append(
                {
                    "button": action_name,
                    "semanticId": MAXIMIZE_SEMANTIC_ID,
                    "path": maximize["path"],
                    "action": "activate",
                    "advertised": ["activate"],
                    "accepted": True,
                    "beforeName": before,
                    "afterName": after,
                    "observed": (
                        "maximize-name-became-restore"
                        if expected_name == "Restore"
                        else "restore-name-became-maximize"
                    ),
                    "passed": after == expected_name,
                }
            )
            if after == "Restore":
                try:
                    document["snapshots"]["maximized"] = self.snapshot_titlebar(
                        container,
                        maximize_name="Restore",
                    )
                except Exception as error:  # noqa: BLE001 - report fail-closed
                    self.fail(f"maximized titlebar snapshot failed: {error}")

        if self.activate(minimize, "minimize"):
            iconified = self.wait_root_iconified()
            document["actions"].append(
                {
                    "button": "minimize",
                    "semanticId": MINIMIZE_SEMANTIC_ID,
                    "path": minimize["path"],
                    "action": "activate",
                    "advertised": ["activate"],
                    "accepted": True,
                    "observed": "root-state-iconified" if iconified else "not-observed",
                    "passed": iconified,
                }
            )

        if self.activate(close, "close"):
            gone = self.wait_app_gone()
            document["actions"].append(
                {
                    "button": "close",
                    "semanticId": CLOSE_SEMANTIC_ID,
                    "path": close["path"],
                    "action": "activate",
                    "advertised": ["activate"],
                    "accepted": True,
                    "observed": "app-bus-disappeared" if gone else "not-observed",
                    "passed": gone,
                }
            )

        document["finishedAt"] = utc_now()
        document["failures"] = self.failures
        document["result"] = "passed" if not self.failures else "failed"
        return document


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app-name", default="MoUI Showcase")
    parser.add_argument("--output")
    parser.add_argument("--timeout-ms", type=int, default=30000)
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    options = parse_args(argv)
    document: dict
    exit_code = 0
    try:
        client = AtspiClient()
        probe = TitlebarProbe(client, options.app_name, options.timeout_ms)
        document = probe.run()
        exit_code = 0 if document["result"] == "passed" else 1
    except Exception as error:  # noqa: BLE001 - fail closed with a report
        document = {
            "schemaVersion": 1,
            "client": "direct-gdbus-atspi",
            "mode": "linux-csd-titlebar",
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
