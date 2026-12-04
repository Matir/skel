#!/usr/bin/env python3
"""
Launch desktop files from ~/.config/autostart
"""

import glob
import os.path
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

dirname = os.path.expanduser("~/.config/autostart")
for desktop in sorted(glob.glob(os.path.join(dirname, "*.desktop"))):
    try:
        fp = Gio.DesktopAppInfo.new_from_filename(desktop)
    except (TypeError, GLib.Error):
        continue
    if fp is None:
        continue
    if fp.get_is_hidden():
        continue
    if fp.has_key("X-GNOME-Autostart-enabled") and not fp.get_boolean("X-GNOME-Autostart-enabled"):
        continue
    if not fp.get_show_in(None):
        continue
    try:
        fp.launch_uris([], None)
    except GLib.Error as err:
        print(f"Failed to launch {desktop}: {err}", file=sys.stderr)
