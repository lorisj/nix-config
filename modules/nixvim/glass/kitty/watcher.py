"""Event-driven, per-OS-window background blur for native Neovim splits.

Neovim publishes geometry via a Kitty user variable. Rendering happens in a
worker only on layout changes; there is no animation or permanent polling loop.
"""
import atexit
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from kitty.fast_data_types import add_timer, get_options, viewport_for_window
from kitty.utils import log_error

PYTHON = "@python@"
RENDERER = "@renderer@"
BACKGROUND = "@background@"
LAYOUT_VAR = "glass_panes"
HOLD_VAR = "glass_static_background"
layouts = {}
states = {}
storage = tempfile.TemporaryDirectory(prefix="kitty-glass-")


def mark_windows(manager, hold):
    # Background images belong to an OS window, not an individual terminal.
    # Mark *all* its tabs so the animation controller cannot target a sibling.
    for tab in manager.tabs:
        for window in tab:
            if hold:
                window.user_vars[HOLD_VAR] = "1"
            else:
                window.user_vars.pop(HOLD_VAR, None)


def job_for(manager):
    _, _, width, height, _, ch = viewport_for_window(manager.os_window_id)
    windows = []
    for window in manager.active_tab or ():
        layout = layouts.get(window.id)
        if not layout or not window.is_visible_in_layout or not window.screen.is_using_alternate_linebuf():
            continue
        g = window.geometry
        top, bottom = g.top, g.bottom
        if window.show_title_bar:
            if get_options().window_title_bar == "top":
                top += ch
            else:
                bottom -= ch
        windows.append({"layout": layout, "rect": [g.left, top, g.right - g.left, bottom - top]})
    return {"size": [width, height], "windows": windows} if windows else None


def stop_worker(state):
    process = state.pop("process", None)
    if process is not None and process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=1)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
    path = state.pop("output", None)
    if path:
        path.unlink(missing_ok=True)


def restore(boss, os_id, state):
    stop_worker(state)
    if manager := boss.os_window_map.get(os_id):
        if state.get("held"):
            boss.set_background_image(None, (os_id,), False, None, global_index=0)
        mark_windows(manager, False)
    state.clear()


def update(boss, os_id):
    state = states.setdefault(os_id, {})
    state["queued"] = False
    manager = boss.os_window_map.get(os_id)
    job = job_for(manager) if manager else None
    if not job:
        restore(boss, os_id, state)
        states.pop(os_id, None)
        return
    request = json.dumps(job, sort_keys=True)
    state["wanted"] = request
    mark_windows(manager, True)
    state["held"] = True
    if state.get("rendered") == request or state.get("process"):
        return
    fingerprint = hashlib.sha256(request.encode()).hexdigest()[:16]
    output = Path(storage.name) / f"{os_id}-{fingerprint}.png"
    state["output"] = output
    try:
        process = subprocess.Popen([PYTHON, RENDERER, BACKGROUND, str(output)],
                                   stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL)
    except OSError as error:
        log_error(f"Glass background worker could not start: {error}")
        restore(boss, os_id, state)
        return
    process.stdin.write(request.encode())
    process.stdin.close()
    state["process"] = process

    def finish(timer_id):
        if states.get(os_id) is not state or state.get("process") is not process:
            return
        if process.poll() is None:
            add_timer(finish, .03, False)
            return
        state.pop("process", None)
        try:
            if process.returncode:
                log_error("Glass background rendering failed; restoring the configured wallpaper")
                restore(boss, os_id, state)
                return
            if state.get("wanted") == request and os_id in boss.os_window_map:
                boss.set_background_image(str(output), (os_id,), False, "scaled", output.read_bytes())
                state["rendered"] = request
        finally:
            output.unlink(missing_ok=True)
            state.pop("output", None)
        if state.get("wanted") != request:
            update(boss, os_id)

    add_timer(finish, .03, False)


def schedule(boss, window, data):
    os_id = window.os_window_id
    state = states.setdefault(os_id, {})
    if state.get("held") and (manager := boss.os_window_map.get(os_id)):
        mark_windows(manager, True)
    if not state.get("queued"):
        state["queued"] = True
        add_timer(lambda timer_id: update(boss, os_id), .04, False)


def on_set_user_var(boss, window, data):
    if data["key"] != LAYOUT_VAR:
        return
    layouts.pop(window.id, None)
    value = data.get("value")
    if value and len(value) < 32768:
        try:
            layout = json.loads(value)
            assert 0 < layout["columns"] <= 2000 and 0 < layout["lines"] <= 1000
            assert len(layout["panes"]) <= 128 and len(layout.get("holes", [])) <= 128
            for rect in layout["panes"] + layout.get("holes", []):
                assert all(type(rect[key]) is int and 0 <= rect[key] <= 2000
                           for key in ("row", "col", "width", "height"))
            layouts[window.id] = layout
        except (ValueError, TypeError, KeyError, AssertionError):
            log_error("Ignoring invalid Glass pane geometry")
    schedule(boss, window, data)


def on_close(boss, window, data):
    layouts.pop(window.id, None)
    schedule(boss, window, data)


def on_cmd_startstop(boss, window, data):
    # Also recovers from a crashed editor when shell integration reports exit.
    if not data.get("is_start"):
        layouts.pop(window.id, None)
        window.user_vars.pop(LAYOUT_VAR, None)
        schedule(boss, window, data)


def cleanup():
    for state in states.values():
        stop_worker(state)
    storage.cleanup()


on_resize = schedule
on_focus_change = schedule
on_tab_bar_dirty = schedule
atexit.register(cleanup)
