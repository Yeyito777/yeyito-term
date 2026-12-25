"""A local owner of st-play's pipe. No terminal or display."""
import base64
import os
import select
import subprocess
import sys
import tempfile
import time

with tempfile.TemporaryDirectory() as directory:
    clip = directory + '/short.mp4'
    subprocess.run(['ffmpeg', '-v', 'error', '-f', 'lavfi', '-i',
                    'color=size=64x48:rate=10:duration=0.5', '-c:v', 'libx264',
                    '-threads', '1', '-bf', '0', '-g', '10', clip], check=True)
    play = subprocess.Popen([sys.argv[1], '--pipe', '--id', '1', '--link', 'local',
                             '--copy', clip], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    pending = b''
    commands = []
    deadline = time.monotonic() + 10
    try:
        while True:
            if b'\033\\' not in pending:
                left = deadline - time.monotonic()
                assert left > 0 and select.select([play.stdout], [], [], left)[0], commands
                part = os.read(play.stdout.fileno(), 65536)
                assert part, commands
                pending += part
                continue
            apc, pending = pending.split(b'\033\\', 1)
            assert apc.startswith(b'\033_Ga=v,i=1,k=')
            kind = apc.split(b'k=')[1][:1]
            if kind == b'c':
                reply = b'OK video=h264 audio=aac max=4096x4096'
            elif kind == b'q':
                if b'e' in commands:
                    break
                reply = b'OK ' + base64.b64decode(apc.split(b';')[1]) + b' state=buffering pos=-1'
            else:
                commands.append(kind)
                continue
            play.stdin.write(b'\033_Gi=1;' + reply + b'\033\\')
            play.stdin.flush()
        play.stdin.write(b'\033_!quit\033\\')
        play.stdin.flush()
        assert play.wait(timeout=3) == 0
        assert b''.join(commands) == b'oddddde', commands
        print('st-play: all five packets before end')
    finally:
        if play.poll() is None:
            play.kill()
            play.wait()
