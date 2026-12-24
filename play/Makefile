# st-play, the video player: see ../docs/video.md. It needs the ffmpeg libraries.
PKG_CONFIG ?= pkg-config
PKGS = libavformat libavcodec libswscale libswresample libavutil
CFLAGS = -O2 -g -Wall -Wextra
OBJ = st-play.o media.o flow.o out.o input.o

st-play: $(OBJ)
	$(CC) -o $@ $(OBJ) `$(PKG_CONFIG) --libs $(PKGS)` -lpthread -lm
%.o: %.c flow.h input.h media.h out.h selectpoll.h
	$(CC) $(CFLAGS) `$(PKG_CONFIG) --cflags $(PKGS)` -c $< -o $@
