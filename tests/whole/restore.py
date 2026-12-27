"""Close and restore an st -e window, then check what the program actually received."""
import json, os, shutil, subprocess, sys, tempfile, time
from pathlib import Path

import pair

CHILD = """import json, pathlib, sys, time
p = pathlib.Path('partial')
p.write_text(json.dumps(sys.argv[1:]))
p.rename('received')
time.sleep(30)
"""


def check(home, display, command, expected, oversized=False):
    term = home / 'term'
    ready = home / 'received'
    env = dict(os.environ, HOME=str(home), SHELL='/bin/sh', DISPLAY=display)
    for phase in ('first start', 'restored'):
        with subprocess.Popen(pair.ours(str(term)) + command, env=env, cwd=home) as p:
            try:
                end = time.monotonic() + 12
                while not ready.exists() and p.poll() is None and time.monotonic() < end:
                    time.sleep(.02)
                assert ready.exists(), f'{phase}: child did not start'
                received = json.loads(ready.read_text())
                assert received == expected, (phase, received, expected)
            finally:
                p.terminate()
                p.wait(10)
        ready.unlink()
        save, = (term / 'data').glob('*.save')
        if oversized:
            # ps_writescreen stores the command's byte count at offset 40.
            assert save.read_bytes()[40:44] == bytes(4)
            break
        command = ['--from-save', save.stem]
    save.unlink()


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        shutil.copytree(Path(sys.argv[1]) / 'term', home / 'term', ignore=shutil.ignore_patterns('data'))
        (home / 'term/data').mkdir()
        (home / 'child.py').write_text(CHILD)
        server = subprocess.Popen(['Xvfb', '-displayfd', '1', '-noreset', '-nolisten', 'tcp'], stdout=subprocess.PIPE)
        try:
            display = ':' + str(int(server.stdout.readline()))
            args = ['two words', '', '中文']
            check(home, display, ['-e', sys.executable, 'child.py', *args], args)
            args = ["O'Brien", 'x y', '']
            check(home, display, ['-e', sys.executable, '-c', CHILD, *args], args)
            check(home, display, ['-e', sys.executable, '-c', CHILD], [])
            check(home, display, ['-e', 'sh', '-c', 'python3 child.py "$@"', 'sh', *args], args)
            check(home, display, ['-e', '/bin/sh', '-ic', 'python3 child.py "a b"'], ['a b'])
            args = ['x' * 4096]
            check(home, display, ['-e', sys.executable, 'child.py', *args], args, oversized=True)
        finally:
            server.terminate()
            server.wait(10)
    print('restored command and arguments are the same')
