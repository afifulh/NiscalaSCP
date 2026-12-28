#ifndef PTY_BRIDGE_H
#define PTY_BRIDGE_H

#include <stdint.h>
#include <sys/types.h>

/// Spawns a child process inside a real controlling PTY using forkpty().
/// Returns child PID (> 0) on success and writes the master FD to *out_master_fd.
/// Returns -1 on failure.
pid_t macscp_pty_spawn(
    const char *executable,
    const char *const *argv,
    const char *working_dir,
    uint16_t rows,
    uint16_t cols,
    int *out_master_fd
);

/// Updates PTY window size (TIOCSWINSZ) so the shell & CLI tools wrap properly.
int macscp_pty_resize(int master_fd, uint16_t rows, uint16_t cols);

/// Sends a signal to the foreground process group of the PTY (fallback / explicit signal).
int macscp_pty_signal_foreground(int master_fd, int sig);

/// Non-blocking waitpid check; returns 1 if child exited, 0 if still running, -1 on error.
int macscp_pty_try_wait(pid_t pid, int *out_status);

#endif
