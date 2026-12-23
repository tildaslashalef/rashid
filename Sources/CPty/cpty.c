#include "CPty.h"

#include <fcntl.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>
#include <util.h>

int cpty_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
               unsigned short cols, unsigned short rows, pid_t *pid) {
    struct winsize size = {.ws_row = rows, .ws_col = cols};
    int fd = -1;
    pid_t child = forkpty(&fd, NULL, NULL, &size);
    if (child < 0) return -1;
    if (child == 0) {
        // Only async-signal-safe calls from here.
        sigset_t none;
        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, NULL);
        for (int s = 1; s < NSIG; s++) signal(s, SIG_DFL);
        if (cwd) (void)chdir(cwd);
        execve(path, argv, envp);
        _exit(127);
    }
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    struct termios t;
    if (tcgetattr(fd, &t) == 0) {
        // Backspace deletes a whole UTF-8 character in canonical mode.
        t.c_iflag |= IUTF8;
        tcsetattr(fd, TCSANOW, &t);
    }
    *pid = child;
    return fd;
}

int cpty_resize(int fd, unsigned short cols, unsigned short rows, unsigned short width, unsigned short height) {
    struct winsize size = {.ws_row = rows, .ws_col = cols, .ws_xpixel = width, .ws_ypixel = height};
    return ioctl(fd, TIOCSWINSZ, &size);
}
