"""What is run in both terminals. A session is a command and steps; after each
step both have to show the same. A step is one of
    k KEYS          keys, in xdotool's words
    t TEXT          text typed
    m X Y           the pointer moved to a place in the window
    c BUTTON X Y    a click there (4 and 5 are the wheel)
    d X Y X2 Y2     a drag with the left button
    s W H           the window's size
    p SECONDS       only time passing
live: run in both at once. Otherwise it is only recorded, because it shows the
time or the machine, and the recording is played to both."""

DOWN, UP = 'k ctrl+d', 'k ctrl+u'

SESSIONS = {
    'nvim': dict(run='nvim -n -i NONE st.c', live=True, steps=[
        'p 0.5', 'k j j j j', 'k ctrl+e ctrl+e ctrl+e', DOWN, DOWN, UP, 'k 5 0 G', 'k z t', 'k V j j', 'k Escape', 'k v e e e', 'k Escape',
        't /term', 'k Return', 'k n', 'k N', 't :vsplit x.c', 'k Return', DOWN, 'k ctrl+w l', 'k G', 'k ctrl+w h', 't :split config.def.h', 'k Return', DOWN,
        't :only', 'k Return', 'k g g', 't onew line é 日本 👍', 'k Escape', 'k u colon Escape', 'c 1 300 200', 'c 5 300 200', 'c 5 300 200', 'c 4 300 200', 'd 200 200 420 300', 'k Escape',
        't :set nowrap', 'k Return', 't :help', 'k Return', DOWN, 's 780 560', 's 964 804', 'k ctrl+v j j l l', 'k Escape', 't :qa!', 'k Return']),
    'nvim_mouse': dict(run='nvim -n -i NONE config.def.h', live=True, steps=['p 1'] + [
        'c 1 300 200', 'c 5 300 200', 'c 5 300 200', 'c 4 300 200', 'd 200 200 420 300', 'k Escape', 'c 1 500 400', 'd 420 300 100 100', 'k Escape'] * 4 + ['t :qa!', 'k Return']),
    'less': dict(run='sh -c "git log --stat -40 | less -R; exec less -R st.c"', live=True, steps=[
        'p 0.5', 'k space', 'k space', 'k b', 'k j', 'k j j j j j', 'k k', 'k d', 'k u colon Escape', 't /macos', 'k Return', 'k n', 'k n', 'k N', 'k G', 'k g',
        'c 5 200 200', 'c 5 200 200', 'c 4 200 200', 's 700 500', 'k space', 's 964 804', 'k q', 'p 0.3', 'k space', 'k space', 'k b', 'k G', 'k q']),
    'diff': dict(run='sh -c "git log -p -12 | less -R"', live=True, steps=[
        'p 0.5'] + ['k space'] * 12 + ['k b', 'k Right', 'k Left', 'k k', 'k k', 'k k', 't /Shift', 'k Return', 'k n', 'k G', 'k q']),
    'fzf': dict(run='sh -c "git ls-files | fzf --height=100% --border --multi --preview \'head -60 {}\'; git ls-files | fzf --height=40% --reverse"', live=True, steps=[
        'p 0.6', 't mac', 'p 0.3', 'k Up', 'k Up', 'k Tab', 'k Up Tab', 'k BackSpace BackSpace BackSpace', 't .md$', 'p 0.3', 'k Down', 'c 1 200 400', 'c 4 200 400', 'k Escape',
        'p 0.4', 't st', 'k Down Down', 'k Return']),
    'zsh': dict(run='zsh -i', live=True, steps=[
        'p 1', 't ls --color=always', 'k Return', 't git status', 'k Return', 't ls ren', 'k Tab', 'k Tab', 'k Tab', 'k ctrl+c',
        't echo "hello world" | grep --color=always wor', 'k Return', 't seq 200', 'k Return', 'c 4 300 300', 'c 4 300 300', 'c 5 300 300', 'k shift+Prior', 'k shift+Next', 'k shift+Next',
        't echo some words to walk over', 'k Escape', 'k b b', 'k v e', 'k Escape', 'k 0', 'k w w', 't ciwnothing', 'k Escape', 'k shift+a', 'k Return',
        't for i in 1 2 3; do printf "\\033[3${i}mcolour $i\\033[0m\\n"; done', 'k Return', 'k Up', 'k Up', 'k ctrl+c', 'k ctrl+r', 't seq', 'k Return', 't make', 'k Escape',
        'k shift+Escape', 'k k k k', 'k V k k', 'k Escape', 'k g g', 'k shift+g', 'k slash', 't colour', 'k Return', 'k n', 'k shift+n', 'k i', 'k ctrl+c',
        'd 60 200 400 300', 'c 1 500 500', 's 600 500', 's 964 804', 't cat st.info', 'k Return', 's 500 700', 's 964 804', 't clear', 'k Return', 't exit']),
    'vim_nav': dict(run='sh -c "git log --stat -30 | cat; ls -la; exec zsh -f"', live=True, steps=[
        'p 0.8', 'k shift+Escape', 'k k k k k', 'k ctrl+u', 'k ctrl+u', 'k ctrl+d', 'k V', 'k ctrl+u', 'k Escape', 'k v 3 b k', 'k Escape', 'k ctrl+v k k k l l l l', 'k Escape',
        'k 0', 'k w', 'k dollar', 'k f a', 'k H', 'k M', 'k L', 'k braceleft', 'k g g', 't /st', 'k Return', 'k n', 'k n', 'k N', 't ?md', 'k Return', 'k n',
        't :notify hello there', 'k Return', 'p 0.3', 't :foo', 'k Escape', 'k 0', 'k v l', 'k Escape', 'k Escape', 't :noh', 'k Return', 'k y y', 'k shift+g', 'k i', 't pwd', 'k Return']),
    'zoom': dict(run='sh -c "ls -la; exec cat"', live=True, steps=[
        'p 0.5', 'k ctrl+shift+plus', 'k ctrl+shift+plus', 'k ctrl+shift+underscore', 't typed', 'k ctrl+shift+parenright', 'k Return', 'k ctrl+shift+underscore', 'k ctrl+shift+parenright']),
    'htop': dict(run='unshare -rpf --mount-proc sh -c "sleep 100 & sleep 200 & sh -c \'while :; do :; done\' & exec htop -d 5"', steps=[
        'p 1.5', 'k Down', 'k Down', 'k F5', 'p 0.6', 'k F6', 'k Down', 'k Escape', 'k F2', 'k Down', 'k Down', 'k Escape', 'k F1', 'k Escape', 'k u colon Escape', 'k Escape', 'c 1 200 300', 'k q']),
    'vttest': dict(run='VTTEST', steps=[
        'p 0.5', 't 1', 'k Return'] + ['k Return'] * 6 + ['t 2', 'k Return'] + ['k Return'] * 15 + ['t 3', 'k Return', 't 8', 'k Return', 'k Return', 'k Return', 't 0', 'k Return',
        't 8', 'k Return'] + ['k Return'] * 14 + ['t 11', 'k Return', 't 6', 'k Return', 't 2', 'k Return', 'k Return', 't 3', 'k Return', 'k Return', 't 0', 'k Return', 't 0', 'k Return',
        't 0', 'k Return']),
    # A browser of its own (VBT_HOME), on the page beside this file.
    'browser': dict(run='BROWSER', steps=[
        'p 6', 'k j j j', 'k j j j', 'k d', 'k d', 'k u colon Escape', 'k G', 'k g g', 'k f', 'k Escape', 'k slash', 't village', 'k Return', 'k n', 'k n', 'k N', 'k Escape',
        'c 5 400 400', 'c 5 400 400', 'c 4 400 400', 'k colon', 't set', 'k Escape', 'k o', 't abc', 'k Escape', 's 700 500', 's 964 804', 'k g g', 'k v', 'k j j', 'k Escape']),
}

