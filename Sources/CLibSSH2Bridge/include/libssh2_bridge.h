#ifndef LIBSSH2_BRIDGE_H
#define LIBSSH2_BRIDGE_H

#include <libssh2.h>
#include <libssh2_sftp.h>
#include <stddef.h>
#include <stdint.h>

// Global init/exit
int macscp_ssh_global_init(void);

// Session lifecycle
LIBSSH2_SESSION *macscp_ssh_session_init(void);
int macscp_ssh_session_handshake(LIBSSH2_SESSION *session, int sock);
void macscp_ssh_session_disconnect(LIBSSH2_SESSION *session, const char *description);
void macscp_ssh_session_free(LIBSSH2_SESSION *session);
int macscp_ssh_last_error(LIBSSH2_SESSION *session, char **errmsg, int *errmsg_len);
const char *macscp_ssh_hostkey_hash_sha256(LIBSSH2_SESSION *session);
const char *macscp_ssh_hostkey_type_name(LIBSSH2_SESSION *session);
void macscp_ssh_keepalive_config(LIBSSH2_SESSION *session, int want_reply, unsigned interval);
int macscp_ssh_keepalive_send(LIBSSH2_SESSION *session, int *seconds_to_next);

// Authentication
int macscp_ssh_auth_password(LIBSSH2_SESSION *session, const char *username, const char *password);
int macscp_ssh_auth_publickey_fromfile(
    LIBSSH2_SESSION *session,
    const char *username,
    const char *publickey,
    const char *privatekey,
    const char *passphrase
);
int macscp_ssh_auth_agent(LIBSSH2_SESSION *session, const char *username);

// SFTP wrappers (replacing libssh2 C macros)
LIBSSH2_SFTP *macscp_sftp_init(LIBSSH2_SESSION *session);
int macscp_sftp_shutdown(LIBSSH2_SFTP *sftp);
unsigned long macscp_sftp_last_error(LIBSSH2_SFTP *sftp);

LIBSSH2_SFTP_HANDLE *macscp_sftp_opendir(LIBSSH2_SFTP *sftp, const char *path);
int macscp_sftp_readdir(
    LIBSSH2_SFTP_HANDLE *handle,
    char *buffer,
    size_t buffer_maxlen,
    char *longentry,
    size_t longentry_maxlen,
    LIBSSH2_SFTP_ATTRIBUTES *attrs
);
int macscp_sftp_closedir(LIBSSH2_SFTP_HANDLE *handle);

LIBSSH2_SFTP_HANDLE *macscp_sftp_open_read(LIBSSH2_SFTP *sftp, const char *path);
LIBSSH2_SFTP_HANDLE *macscp_sftp_open_write(LIBSSH2_SFTP *sftp, const char *path, long mode);
LIBSSH2_SFTP_HANDLE *macscp_sftp_open_resume_write(LIBSSH2_SFTP *sftp, const char *path, long mode);
void macscp_sftp_seek64(LIBSSH2_SFTP_HANDLE *handle, uint64_t offset);
ssize_t macscp_sftp_read(LIBSSH2_SFTP_HANDLE *handle, char *buffer, size_t buffer_maxlen);
ssize_t macscp_sftp_write(LIBSSH2_SFTP_HANDLE *handle, const char *buffer, size_t count);
int macscp_sftp_close(LIBSSH2_SFTP_HANDLE *handle);

int macscp_sftp_stat(LIBSSH2_SFTP *sftp, const char *path, LIBSSH2_SFTP_ATTRIBUTES *attrs);
int macscp_sftp_setstat(LIBSSH2_SFTP *sftp, const char *path, LIBSSH2_SFTP_ATTRIBUTES *attrs);
int macscp_sftp_mkdir(LIBSSH2_SFTP *sftp, const char *path, long mode);
int macscp_sftp_unlink(LIBSSH2_SFTP *sftp, const char *path);
int macscp_sftp_rmdir(LIBSSH2_SFTP *sftp, const char *path);
int macscp_sftp_rename(LIBSSH2_SFTP *sftp, const char *source, const char *destination);
int macscp_sftp_realpath(LIBSSH2_SFTP *sftp, const char *path, char *target, unsigned int target_len);

// Channel / Exec / SCP wrappers
LIBSSH2_CHANNEL *macscp_ssh_open_session(LIBSSH2_SESSION *session);
int macscp_ssh_channel_exec(LIBSSH2_CHANNEL *channel, const char *command);
ssize_t macscp_ssh_channel_read(LIBSSH2_CHANNEL *channel, char *buf, size_t buflen);
ssize_t macscp_ssh_channel_read_stderr(LIBSSH2_CHANNEL *channel, char *buf, size_t buflen);
int macscp_ssh_channel_close(LIBSSH2_CHANNEL *channel);
int macscp_ssh_channel_get_exit_status(LIBSSH2_CHANNEL *channel);
int macscp_ssh_channel_free(LIBSSH2_CHANNEL *channel);

LIBSSH2_CHANNEL *macscp_scp_recv2(LIBSSH2_SESSION *session, const char *path, libssh2_struct_stat *sb);
LIBSSH2_CHANNEL *macscp_scp_send64(
    LIBSSH2_SESSION *session,
    const char *path,
    int mode,
    int64_t size,
    time_t mtime,
    time_t atime
);
ssize_t macscp_ssh_channel_write(LIBSSH2_CHANNEL *channel, const char *buf, size_t buflen);
int macscp_ssh_channel_send_eof(LIBSSH2_CHANNEL *channel);
int macscp_ssh_channel_wait_eof(LIBSSH2_CHANNEL *channel);
int macscp_ssh_channel_wait_closed(LIBSSH2_CHANNEL *channel);

// File type checks
int macscp_sftp_is_dir(unsigned long permissions);
int macscp_sftp_is_link(unsigned long permissions);

#endif
