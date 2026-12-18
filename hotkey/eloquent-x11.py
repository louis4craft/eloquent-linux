#!/usr/bin/env python3
"""Forward one Linux X11 hotkey to the original Eloquent app in its Proton prefix."""

import argparse
import fcntl
import os
import select
import shutil
import signal
import sqlite3
import subprocess
import time
from pathlib import Path
from Xlib import X, XK, display
from Xlib.error import XError


def eloquent_running(prefix):
    # Inspect only Eloquent processes and compare their Wine prefix path.
    for process in Path('/proc').glob('[0-9]*'):
        try:
            if (process / 'comm').read_text().strip() != 'eloquent_prod.e':
                continue
            for variable in (process / 'environ').read_bytes().split(b'\0'):
                if variable.startswith(b'WINEPREFIX=') and Path(os.fsdecode(variable[11:])).resolve() == prefix:
                    return True
        except OSError:
            continue
    return False


def launcher_running(pid):
    if pid is None:
        return False
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False


class Status:
    def __init__(self):
        self.notification_id = None
        self.command = shutil.which('notify-send') if os.environ.get('ELOQUENT_NOTIFY', '1') != '0' else None

    def show(self, text, expiry=2500):
        if self.command is None:
            return
        args = [self.command, '--app-name=Eloquent', '--icon=audio-input-microphone',
                '--transient', '--print-id', f'--expire-time={expiry}']
        if self.notification_id:
            args += ['--replace-id', self.notification_id]
        try:
            response = subprocess.run(args + [text], capture_output=True, text=True, timeout=1.5)
            if response.stdout.strip().isdigit():
                self.notification_id = response.stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            pass


def start_relay(proton, compatdata, exe):
    root = proton.parent
    libs = root / 'files' / 'lib'
    fixes = root / 'protonfixes' / 'files' / 'lib'
    env = os.environ.copy()
    env.update({
        'WINEPREFIX': str(compatdata / 'pfx'),
        'WINEESYNC': '1', 'WINEFSYNC': '1', 'WINEDEBUG': '-all',
        'WINEDLLPATH': ':'.join(str(p) for p in (libs / 'wine/nvidia-libs/nvml/wine', libs / 'vkd3d', libs / 'wine')),
        'LD_LIBRARY_PATH': ':'.join(str(p) for p in (fixes / 'x86_64-linux-gnu', fixes / 'i386-linux-gnu', libs / 'x86_64-linux-gnu', libs / 'i386-linux-gnu')),
    })
    return subprocess.Popen([str(root / 'files/bin/wine'), str(exe)], env=env,
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)


def send(relay, command):
    relay.stdin.write(command)
    relay.stdin.flush()
    if not select.select([relay.stdout], [], [], 4)[0] or relay.stdout.read(1) != b'1':
        raise RuntimeError('The Wine keyboard relay did not acknowledge the event.')


def latest_timestamp(db):
    return db.execute('SELECT COALESCE(MAX(timestamp), 0) FROM history').fetchone()[0]


def latest_record(db, baseline):
    return db.execute('SELECT timestamp, rawTranscription, polishedTranscription FROM history '
                      'WHERE timestamp > ? ORDER BY timestamp LIMIT 1', (baseline,)).fetchone()


def active_window(d):
    prop = d.screen().root.get_full_property(d.intern_atom('_NET_ACTIVE_WINDOW'), X.AnyPropertyType)
    return int(prop.value[0]) if prop is not None and len(prop.value) else 0


def is_eloquent_window(d, window_id):
    try:
        classes = d.create_resource_object('window', window_id).get_wm_class() or ()
        return any('eloquent' in cls.casefold() for cls in classes)
    except XError:
        return False


def paste(text, target, d):
    if active_window(d) != target:
        print('Dictation finished, but the active window changed. Skipping automatic paste.', flush=True)
        return False
    subprocess.run(['xclip', '-selection', 'clipboard', '-in'], input=text.encode('utf-8'),
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True, timeout=5)
    if active_window(d) == target:
        subprocess.run(['xdotool', 'key', '--clearmodifiers', 'ctrl+v'], check=True, timeout=5)
        print('Dictation inserted into the active window.', flush=True)
        return True
    return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compatdata', type=Path, required=True)
    parser.add_argument('--proton', type=Path, required=True)
    parser.add_argument('--relay', type=Path, required=True)
    parser.add_argument('--key', default='Control_L')
    parser.add_argument('--launcher-pid', type=int)
    args = parser.parse_args()
    compatdata = args.compatdata.resolve()
    prefix = compatdata / 'pfx'
    db_path = prefix / 'drive_c/users/steamuser/AppData/Roaming/Google LLC/Eloquent/databases/eloquent_database.db'
    lock = (compatdata / 'x11-hotkey.lock').open('w')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print('An Eloquent X11 bridge is already running.', flush=True)
        return
    # A new prefix may need time to start Eloquent and complete onboarding.
    while not db_path.is_file() or not eloquent_running(prefix):
        if not launcher_running(args.launcher_pid):
            parser.error('Start and set up Eloquent before starting this bridge.')
        time.sleep(1)
    d = display.Display()
    key = d.keysym_to_keycode(XK.string_to_keysym(args.key))
    if not key:
        parser.error(f'Unknown X11 key: {args.key}')
    db = sqlite3.connect(db_path.as_uri() + '?mode=ro', uri=True, timeout=2)
    relay = start_relay(args.proton.resolve(), compatdata, args.relay.resolve())
    running = True
    held = False
    candidate = None
    session = None
    pending = None
    previous_pressed = False
    suppress_until_release = False
    status = Status()
    last_process_check = time.monotonic()

    def stop(_signum, _frame):
        nonlocal running
        running = False

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    print(f'Eloquent X11 bridge ready. Hold {args.key} alone to dictate.', flush=True)
    try:
        while running and relay.poll() is None:
            now = time.monotonic()
            if now - last_process_check >= 1:
                if not eloquent_running(prefix):
                    break
                last_process_check = now
            keymap = d.query_keymap()
            mask = 1 << (key % 8)
            down = bool(keymap[key // 8] & mask)
            other_down = any(bits & (~mask if index == key // 8 else 255)
                             for index, bits in enumerate(keymap))
            if not down:
                suppress_until_release = False
                candidate = None
            if down and not previous_pressed and not other_down and pending is None and not suppress_until_release:
                target = active_window(d)
                if target and not is_eloquent_window(d, target):
                    candidate = (now, target)
            if down and other_down:
                suppress_until_release = True
                candidate = None
            if candidate and down and not other_down and not held and now - candidate[0] >= 0.18:
                if active_window(d) != candidate[1]:
                    candidate = None
                    continue
                baseline = latest_timestamp(db)
                send(relay, b'd')
                held = True
                session = (candidate[1], baseline)
                candidate = None
                print('Recording started.', flush=True)
                status.show('Eloquent is recording', 0)
            if held and (not down or other_down):
                send(relay, b'u')
                held = False
                if not other_down:
                    pending = (session[0], session[1], now, None)
                    print('Recording stopped; waiting for Eloquent.', flush=True)
                    status.show('Eloquent is processing…', 0)
                else:
                    print('Cancelled because another key was pressed.', flush=True)
                    status.show('Eloquent recording stopped')
                session = None
            if pending:
                target, baseline, stopped, first_seen = pending
                row = latest_record(db, baseline)
                if row:
                    if first_seen is None:
                        first_seen = now
                        pending = (target, baseline, stopped, first_seen)
                    if (row[2] or now - first_seen >= 2.0) and not down and not other_down:
                        result = row[2] or row[1]
                        if result.strip():
                            if paste(result, target, d):
                                status.show('Eloquent: text inserted')
                            else:
                                status.show('Eloquent: dictation is in History')
                        else:
                            print('No speech was recognized.', flush=True)
                            status.show('Eloquent: no speech recognized')
                        pending = None
                        # Ignore the synthetic Ctrl+V used by the paste operation.
                        suppress_until_release = True
                if pending and now - stopped >= 45:
                    print('Timed out waiting for Eloquent.', flush=True)
                    status.show('Eloquent: dictation timed out')
                    pending = None
            previous_pressed = down
            time.sleep(0.025 if held or candidate or not pending else 0.10)
    finally:
        if held or pending:
            status.show('Eloquent hotkey stopped')
        try:
            if held:
                send(relay, b'u')
            relay.stdin.write(b'q')
            relay.stdin.flush()
        except (BrokenPipeError, OSError, RuntimeError):
            pass
        try:
            relay.wait(timeout=3)
        except subprocess.TimeoutExpired:
            relay.terminate()
        db.close()
        d.close()
        lock.close()


if __name__ == '__main__':
    main()
