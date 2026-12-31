#include "CPty.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <termios.h>
#include <unistd.h>
#include <util.h>

int cpty_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
               unsigned short cols, unsigned short rows, pid_t *pid, int *control) {
    struct winsize size = {.ws_row = rows, .ws_col = cols};
    int fd = -1;
    // Tells the child to go on. Its end closes by itself when the program
    // starts; else it says why that didn't.
    int talk[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, talk) < 0) return -1;
    fcntl(talk[0], F_SETFD, FD_CLOEXEC);
    fcntl(talk[1], F_SETFD, FD_CLOEXEC);
    // The terminal is set up before the program is there. Changing it as the
    // program ends makes macOS throw away the last of what it printed.
    int slave = -1;
    pid_t child = -1;
    if (openpty(&fd, &slave, NULL, NULL, &size) == 0) {
        fcntl(fd, F_SETFD, FD_CLOEXEC);
        fcntl(slave, F_SETFD, FD_CLOEXEC);
        // Its users wait with poll, so that they can be told to stop.
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
        struct termios t;
        if (tcgetattr(slave, &t) == 0) {
            // Backspace deletes a whole UTF-8 character in canonical mode.
            t.c_iflag |= IUTF8;
            tcsetattr(slave, TCSANOW, &t);
        }
        child = fork();
    }
    if (child < 0) {
        int reason = errno;
        close(talk[0]);
        close(talk[1]);
        if (fd >= 0) close(fd);
        if (slave >= 0) close(slave);
        errno = reason;
        return -1;
    }
    if (child == 0) {
        // Only async-signal-safe calls from here.
        sigset_t none;
        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, NULL);
        for (int s = 1; s < NSIG; s++) signal(s, SIG_DFL);
        // Its own session, with the terminal as standard input and output.
        int reason = login_tty(slave) == 0 ? 0 : errno;
        // Nothing of Rashid's own files is the program's business.
        int files = getdtablesize();
        if (files > 10240) files = 10240;
        for (int file = 3; file < files; file++) if (file != talk[1]) close(file);
        if (cwd) (void)chdir(cwd);
        char word;
        ssize_t heard;
        do heard = read(talk[1], &word, 1); while (heard < 0 && errno == EINTR);
        if (heard != 1) _exit(127);
        if (reason == 0) {
            execve(path, argv, envp);
            reason = errno;
        }
        (void)!write(talk[1], &reason, sizeof reason);
        _exit(127);
    }
    close(slave);
    close(talk[1]);
    *pid = child;
    *control = talk[0];
    return fd;
}

int cpty_run(int control) {
    int reason = 0, waited;
    // A child that is gone already must not end this with SIGPIPE.
    int yes = 1;
    setsockopt(control, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof yes);
    (void)!write(control, "g", 1);
    ssize_t count = 0;
    // One that takes longer, from a server that doesn't answer for example, is
    // taken as started: whoever waits here holds up every window.
    struct pollfd report = {.fd = control, .events = POLLIN};
    do waited = poll(&report, 1, 2000); while (waited < 0 && errno == EINTR);
    if (waited > 0) do count = read(control, &reason, sizeof reason); while (count < 0 && errno == EINTR);
    close(control);
    return count == sizeof reason ? reason : 0;
}

int cpty_resize(int fd, unsigned short cols, unsigned short rows, unsigned short width, unsigned short height) {
    struct winsize size = {.ws_row = rows, .ws_col = cols, .ws_xpixel = width, .ws_ypixel = height};
    return ioctl(fd, TIOCSWINSZ, &size);
}

int cpty_unread(int terminal) {
    int count = 0;
    return ioctl(terminal, FIONREAD, &count) == 0 ? count : 0;
}
