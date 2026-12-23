#ifndef CPTY_H
#define CPTY_H

#include <sys/types.h>

/// Starts a program on a new pseudo-terminal.
///
/// The program gets argv and envp as given, and starts in cwd when it can.
/// Returns the terminal's file descriptor, which doesn't block, and sets pid,
/// or returns -1 with errno set.
int cpty_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
               unsigned short cols, unsigned short rows, pid_t *pid);

/// Tells the program the new size. Returns 0, or -1 with errno set.
int cpty_resize(int fd, unsigned short cols, unsigned short rows, unsigned short width, unsigned short height);

#endif
