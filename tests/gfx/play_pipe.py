"""A local owner of st-play's pipe. No terminal or display."""
import base64
import os
import select
import subprocess
import sys
import tempfile
import time


def run(directory, seek, prebuffer=200, frames=5):
    clip = directory + '/short.mp4'
    subprocess.run(['ffmpeg', '-y', '-v', 'error', '-f', 'lavfi', '-i',
                    f'color=size=64x48:rate=10:duration={frames / 10}', '-c:v', 'libx264',
                    '-threads', '1', '-bf', '0', '-g', '10', clip], check=True)
    play = subprocess.Popen([sys.argv[1], '--pipe', '--id', '1', '--link', 'local',
                             '--copy', '--start', str(seek), '--prebuffer', str(prebuffer), clip], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    pending = b''
    commands = []
    pings = 0
    start = 0
    shown = []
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
                pings += 1
                assert pings < 12, f"still buffering after {len(shown)} packets"
                seq = base64.b64decode(apc.split(b';')[1])
                reply = b'OK ' + seq + b' state=buffering pos=-1'
            else:
                if kind == b'f':
                    value = base64.b64decode(apc.split(b';')[1])
                    assert value.startswith(b'start=')
                    start = int(value[6:])
                elif kind == b'd':
                    packet = base64.b64decode(apc.split(b';')[1])
                    pts = int.from_bytes(packet[2:10], 'big', signed=True)
                    if pts >= start:
                        shown.append(pts)
                commands.append(kind)
                continue
            play.stdin.write(b'\033_Gi=1;' + reply + b'\033\\')
            play.stdin.flush()
        play.stdin.write(b'\033_!quit\033\\')
        play.stdin.flush()
        assert play.wait(timeout=3) == 0
        assert shown == list(range(int(seek * 1e6), frames * 100000, 100000)), shown
        assert b''.join(commands).replace(b'f', b'') == b'o' + b'd' * frames + b'e', commands
        print('st-play:', frames, 'packets before end, first shown at', shown[0])
    finally:
        if play.poll() is None:
            play.kill()
            play.wait()


with tempfile.TemporaryDirectory() as directory:
    run(directory, 0)
    run(directory, 0.2)
    run(directory, 0, prebuffer=5000, frames=40)
