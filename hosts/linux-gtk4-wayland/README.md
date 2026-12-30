# Ferro Designer — Linux GTK4 / Wayland Host (`linux-gtk4-wayland`)

Native GTK4 + Wayland parity host pairing with the cross-compiled `ferro-designer-core` (`aarch64-unknown-linux-gnu`).

- **Shell:** GTK4 window (`ferro_designer_gtk4.py`) with single top navigation bar, `WebKitGTK` preview/3D stage, and global bottom AI assistant dock.
- **IPC:** `stdio_ndjson` core bridge + Unix domain socket (`ferro-designer.sock`).
- **Secrets:** Secret Service (`libsecret`) via RFC 7636 PKCE (`S256`).
- **Storage:** 8 Linux backends (macOS-only `icloud` omitted) with dead-letter retry queue.

Run headless unit tests:
```sh
python3 -m unittest hosts/linux-gtk4-wayland/test_linux_host.py
```
