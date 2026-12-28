#include "pty_bridge.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <util.h>

pid_t macscp_pty_spawn(
    const char *executable,
    const char *const *argv,
    const char *working_dir,
    uint16_t rows,
    uint16_t cols,
    int *out_master_fd
) {
    struct winsize ws;
    memset(&ws, 0, sizeof(ws));
    ws.ws_row = rows > 0 ? rows : 24;
    ws.ws_col = cols > 0 ? cols : 120;

    int master_fd = -1;
    pid_t pid = forkpty(&master_fd, NULL, NULL, &ws);
    if (pid < 0) {
        return -1;
    }

    if (pid == 0) {
        // Child process: we now have a real controlling terminal (setsid + TIOCSCTTY done by forkpty).
        // Reset default signal handlers so Ctrl+C (SIGINT), Ctrl+\ (SIGQUIT), Ctrl+Z (SIGTSTP) work.
        signal(SIGINT, SIG_DFL);
        signal(SIGQUIT, SIG_DFL);
        signal(SIGTSTP, SIG_DFL);
        signal(SIGPIPE, SIG_DFL);

        if (working_dir && working_dir[0] != '\0') {
            (void)chdir(working_dir);
        }

        setenv("TERM", "xterm-256color", 1);
        setenv("COLORTERM", "truecolor", 1);
        if (!getenv("LANG")) {
            setenv("LANG", "en_US.UTF-8", 1);
        }

        execv(executable, (char *const *)argv);
        _exit(127);
    }

    // Parent process
    (void)fcntl(master_fd, F_SETFD, FD_CLOEXEC);
    if (out_master_fd) {
        *out_master_fd = master_fd;
    }
    return pid;
}

int macscp_pty_resize(int master_fd, uint16_t rows, uint16_t cols) {
    if (master_fd < 0) return -1;
    struct winsize ws;
    memset(&ws, 0, sizeof(ws));
    ws.ws_row = rows > 0 ? rows : 24;
    ws.ws_col = cols > 0 ? cols : 120;
    return ioctl(master_fd, TIOCSWINSZ, &ws);
}

int macscp_pty_signal_foreground(int master_fd, int sig) {
    if (master_fd < 0) return -1;
    pid_t pgrp = tcgetpgrp(master_fd);
    if (pgrp > 0) {
        return kill(-pgrp, sig);
    }
    return -1;
}

int macscp_pty_try_wait(pid_t pid, int *out_status) {
    if (pid <= 0) return -1;
    int status = 0;
    pid_t res = waitpid(pid, &status, WNOHANG);
    if (res == pid) {
        if (out_status) *out_status = status;
        return 1;
    }
    return res == 0 ? 0 : -1;
}
