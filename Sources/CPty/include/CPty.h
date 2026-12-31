#ifndef CPTY_H
#define CPTY_H

#include <sys/types.h>

/// Makes a new pseudo-terminal, with a process on it that becomes a program.
///
/// The program gets argv and envp as given, and starts in cwd when it can.
/// Returns the terminal's file descriptor, which doesn't block, and sets pid and
/// control, or returns -1 with errno set. The process waits for cpty_run.
int cpty_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
               unsigned short cols, unsigned short rows, pid_t *pid, int *control);

/// Lets the program start, once somebody reads what it prints, and closes
/// control. Waits until it runs, for two seconds at most. Returns 0, or the errno
/// that says why it can't.
int cpty_run(int control);

/// Tells the program the new size. Returns 0, or -1 with errno set.
int cpty_resize(int fd, unsigned short cols, unsigned short rows, unsigned short width, unsigned short height);

/// How many bytes that were typed the program hasn't read yet.
int cpty_unread(int terminal);

#endif
