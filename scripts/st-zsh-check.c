/* Linux, opt in. Compare the context of two pty_open calls without handing
 * environment values to the terminal. Never read the contents of history,
 * startup files or the other files named in zsh-inputs. */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <openssl/evp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static EVP_MD_CTX *ctx;

static void add(const void *data, size_t n) {
    if (EVP_DigestUpdate(ctx, data, n) != 1) exit(1);
}

static void watch(const char *path) {
    struct stat st;
    add(path, strlen(path) + 1);
    if (stat(path, &st)) {
        if (errno != ENOENT) exit(1);
        add("-", 1);
        return;
    }
    add("+", 1);
    add(&st.st_dev, sizeof st.st_dev);
    add(&st.st_ino, sizeof st.st_ino);
    add(&st.st_size, sizeof st.st_size);
    add(&st.st_ctim, sizeof st.st_ctim);
    add(&st.st_mtim, sizeof st.st_mtim);
}

int main(int argc, char **argv) {
    const char *home = getenv("HOME"), *shell = getenv("SHELL");
    char cwd[PATH_MAX];
    if (argc != 2 || !home || strcmp(home, argv[1]) || !getcwd(cwd, sizeof cwd) ||
        strcmp(cwd, home) || getenv("ZDOTDIR") || !shell ||
        (strcmp(shell, "/usr/bin/zsh") && strcmp(shell, "/bin/zsh"))) return 1;

    ctx = EVP_MD_CTX_new();
    if (!ctx || !EVP_DigestInit_ex(ctx, EVP_sha256(), NULL)) return 1;
    mode_t mask = umask(077);
    add(&mask, sizeof mask);
    for (char **e = environ; *e; e++) add(*e, strlen(*e) + 1);
    add("", 1);
    watch(shell);
    static const char *paths[] = {
        "/etc/zsh/zshenv", "/etc/zsh/zshrc", "/etc/zshenv", "/etc/zshrc",
        ".zshenv", ".zshenv.zwc", ".zshrc", ".zshrc.zwc", ".zshhistory",
        ".zcompdump", ".zcompdump.zwc", ".config/st/zsh-inputs", NULL
    };
    for (int i = 0; paths[i]; i++) watch(paths[i]);

    FILE *f = fopen(".config/st/zsh-inputs", "r");
    if (!f && errno != ENOENT) return 1;
    if (f) {
        char path[PATH_MAX + 1];
        while (fgets(path, sizeof path, f)) {
            path[strcspn(path, "\n")] = 0;
            if (strlen(path) >= PATH_MAX) return 1;
            if (*path && *path != '#') watch(path);
        }
        if (ferror(f) || fclose(f)) return 1;
    }
    unsigned char sum[32];
    unsigned n;
    if (!EVP_DigestFinal_ex(ctx, sum, &n) || n != sizeof sum) return 1;
    EVP_MD_CTX_free(ctx);
    for (unsigned i = 0; i < n; i++) printf("%02x", sum[i]);
    return fflush(stdout) != 0;
}
