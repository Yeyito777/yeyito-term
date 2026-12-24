#!/bin/sh
# For pair.sh, as SHOW: the ssh box and a notification of two lines over some text.
stty raw -echo; sleep 1.5
i=0; while [ $i -lt 20 ]; do printf '\033[4%dm row %d of some text to stand behind the boxes, quite a long line of it \033[0m\r\n' $((i%7+1)) $i; i=$((i+1)); done
printf '\033]778;ssh;user@example-host.net\007'
xprop -id "$WINDOWID" -f _ST_NOTIFY 8u -set _ST_NOTIFY "Build finished
all 12 tests passed, élève"
sleep 100
