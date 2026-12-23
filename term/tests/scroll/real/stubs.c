/* Functions of x.c and others that ref.c needs to be there and to do nothing.
 * Apart, so that no header objects to how they are declared. */
#define STUB(name) void name() { }
STUB(xbell) STUB(xcleanup) STUB(xclipcopy) STUB(clippaste) STUB(xloadcols) STUB(xseticontitle) STUB(xsettitle)
STUB(xsetcwd) STUB(xsetgraphicsmode) STUB(xsetpointermotion) STUB(xsetmousecursor) STUB(xsetsel) STUB(xsetimage)
STUB(xximspot) STUB(xclip5522read) STUB(cmdline_open) STUB(cmdline_open_search) STUB(sshind_hide) STUB(sshind_show)
STUB(persist_cleanup) STUB(persist_save) STUB(persist_set_altcmd) STUB(persist_set_cwd)
int clip5522_parse_read() { return 0; }
STUB(clip5522_request_free)
int video_format_status() { return 0; }
int video_parse_config() { return 0; }
int video_parse_packet() { return 0; }
int video_parse_settings() { return 0; }
int video_text_int() { return 0; }
