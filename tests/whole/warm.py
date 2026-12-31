"""Linux: claim a real hidden spare repeatedly and check which shell st kept."""
import os
from pathlib import Path
import shutil
import subprocess as sp
import tempfile
import time

root = Path(__file__).resolve().parents[2]
cbang = os.environ.get('CBANG', str(Path.home() / 'Workspace/active-development/cbang/cbang'))

with tempfile.TemporaryDirectory() as tmp:
    base = Path(tmp)
    home, term = base / 'home', base / 'term'
    data = term / 'data'
    home.mkdir()
    (home / '.config/st').mkdir(parents=True)
    (home / '.config/st/zsh-inputs').write_text('extra.zsh\n')
    data.mkdir(parents=True)
    saved = home / 'saved'
    saved.mkdir()
    (saved / 'generic-data.save').write_text(f'cwd={saved}\n')
    (home / '.zshrc').write_text('PROMPT="test> "\n')
    helper = base / 'check'
    sp.run(['cc', '-Wall', '-Wextra', '-O2', root / 'scripts/st-zsh-check.c', '-lcrypto', '-o', helper], check=True)
    (data / 'warm-zsh').write_bytes(os.fsencode(helper) + b'\0' + os.fsencode(home))
    shutil.copytree(root / 'changeable', term / 'changeable')
    (term / 'changeable/main.cbang').write_text("""
bool announced;
void init() {
    try app_init();
    if (spare() && (file_size("warm-zsh") catch 0L) == 0L) { quit(); }
}
void tick() {
    try app_tick();
    if (app_state == 4 && core_pty != 0 && !announced) {
        byte pid[32];
        int n = try sputi(pid, 0, try ttypid());
        try file_write("waiting", pid, n);
        announced = true;
    }
    if (app_state == 1) {
        print("started", try ttypid(), app_saved, opt_cmd);
        quit();
    }
}
""")
    sp.run([cbang, 'build', term], check=True)
    env = dict(HOME=str(home), SHELL='/usr/bin/zsh', PATH='/usr/bin:/bin', CBANG_TEST_SPARE='1')
    start = [cbang, '--headless', '--many', '--allow', 'pty,files']
    child = sp.Popen(start + ['--spare-waits', term], env=env, cwd=home)

    def claim(name, *args, cwd=home):
        marker = data / 'waiting'
        end = time.monotonic() + 6
        while not marker.exists():
            if time.monotonic() > end:
                raise RuntimeError(f'{name}: no waiting shell')
            time.sleep(.01)
        old = int(marker.read_text())
        marker.unlink()
        if name == 'environment':
            env['TEST_NEW_VARIABLE'] = 'yes'
        if name == 'history':
            (home / '.zshhistory').write_text('echo next\n')
        if name == 'config':
            with (home / '.zshrc').open('a') as f:
                f.write('# changed\n')
        if name == 'extra input':
            (home / 'extra.zsh').touch()
        if name == 'disabled':
            (data / 'warm-zsh').unlink()
        r = sp.run(start + ['--spare', term, '--', *args], capture_output=True, text=True,
                   cwd=cwd, env=env, timeout=8, check=True)
        line = next(s for s in r.stdout.splitlines() if s.startswith('started '))
        _, pid, restored, cmd = line.split()
        assert int(pid) > 0 and (int(pid) == old) == (name == 'reuse'), (name, old, line)
        assert (restored == 'true') == (name == 'restore'), (name, line)
        assert (int(cmd) >= 0) == (name == 'command'), (name, line)
        print(name, 'ok', flush=True)

    try:
        claim('reuse')
        claim('command', '-e', '/bin/cat')
        claim('restore', '--from-save', saved)
        claim('cwd', cwd=saved)
        claim('environment')
        claim('history')
        claim('config')
        claim('extra input')
        claim('reuse')
        claim('disabled')
    finally:
        sp.run([cbang, 'quit', term], capture_output=True)
        try:
            child.wait(timeout=3)
        except sp.TimeoutExpired:
            child.terminate()
            child.wait(timeout=3)
