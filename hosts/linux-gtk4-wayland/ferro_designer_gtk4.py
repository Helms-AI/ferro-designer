"""Ferro Designer — GTK4 / Wayland-native Linux Parity Host."""

from __future__ import annotations

import sys
from ferro_core_bridge import FerroCoreBridge, discover_provider_groups


def main() -> int:
    try:
        import gi  # type: ignore[import-not-found]
        gi.require_version("Gtk", "4.0")
        from gi.repository import Gtk  # type: ignore[import-not-found]
    except Exception:
        print("GTK4 Python bindings unavailable; install python3-gi gir1.2-gtk-4.0 gir1.2-webkit-6.0.", file=sys.stderr)
        return 1

    bridge = FerroCoreBridge()
    bridge.start()

    class FerroDesignerApp(Gtk.Application):
        def __init__(self) -> None:
            super().__init__(application_id="ai.helms.ferrodesigner")

        def do_activate(self) -> None:  # type: ignore[override]
            win = Gtk.ApplicationWindow(application=self, title="Ferro Designer")
            win.set_default_size(1320, 840)

            root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
            topbar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            for label, slug in [
                ("Projects", "projects"),
                ("Design System", "design-system"),
                ("App Designer", "app-designer"),
                ("Asset Forge", "asset-forge"),
            ]:
                btn = Gtk.Button(label=label)
                btn.connect("clicked", lambda _b, s=slug: bridge.send({"op": "nav", "screen": s}))
                topbar.append(btn)

            stage = Gtk.Label(label="Ferro Designer · GTK4 / Wayland Stage")
            stage.set_vexpand(True)

            dock = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            entry = Gtk.Entry()
            entry.set_placeholder_text("Ask anything…")
            entry.set_hexpand(True)
            groups = discover_provider_groups()
            labels = [f"{g.provider} · {g.models[0].label}" for g in groups if g.models] or ["No harness detected"]
            combo = Gtk.DropDown.new_from_strings(labels)
            send_btn = Gtk.Button(label="↑")
            dock.append(entry)
            dock.append(combo)
            dock.append(send_btn)

            root.append(topbar)
            root.append(stage)
            root.append(dock)
            win.set_child(root)
            win.present()

    app = FerroDesignerApp()
    rc = int(app.run(None))
    bridge.stop()
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
