#include "libssh2_bridge.h"
#include <string.h>

int macscp_ssh_global_init(void) {
    return libssh2_init(0);
}

LIBSSH2_SESSION *macscp_ssh_session_init(void) {
    return libssh2_session_init();
}

int macscp_ssh_session_handshake(LIBSSH2_SESSION *session, int sock) {
    return libssh2_session_handshake(session, sock);
}

void macscp_ssh_session_disconnect(LIBSSH2_SESSION *session, const char *description) {
    libssh2_session_disconnect(session, description);
}

void macscp_ssh_session_free(LIBSSH2_SESSION *session) {
    libssh2_session_free(session);
}

int macscp_ssh_last_error(LIBSSH2_SESSION *session, char **errmsg, int *errmsg_len) {
    return libssh2_session_last_error(session, errmsg, errmsg_len, 0);
}

const char *macscp_ssh_hostkey_hash_sha256(LIBSSH2_SESSION *session) {
    return libssh2_hostkey_hash(session, LIBSSH2_HOSTKEY_HASH_SHA256);
}

const char *macscp_ssh_hostkey_type_name(LIBSSH2_SESSION *session) {
    size_t len = 0;
    int type = LIBSSH2_HOSTKEY_TYPE_UNKNOWN;
    (void)libssh2_session_hostkey(session, &len, &type);
    switch (type) {
        case LIBSSH2_HOSTKEY_TYPE_RSA: return "ssh-rsa";
        case LIBSSH2_HOSTKEY_TYPE_DSS: return "ssh-dss";
        case LIBSSH2_HOSTKEY_TYPE_ECDSA_256: return "ecdsa-sha2-nistp256";
        case LIBSSH2_HOSTKEY_TYPE_ECDSA_384: return "ecdsa-sha2-nistp384";
        case LIBSSH2_HOSTKEY_TYPE_ECDSA_521: return "ecdsa-sha2-nistp521";
        case LIBSSH2_HOSTKEY_TYPE_ED25519: return "ssh-ed25519";
        default: return "unknown";
    }
}

void macscp_ssh_keepalive_config(LIBSSH2_SESSION *session, int want_reply, unsigned interval) {
    libssh2_keepalive_config(session, want_reply, interval);
}

int macscp_ssh_keepalive_send(LIBSSH2_SESSION *session, int *seconds_to_next) {
    return libssh2_keepalive_send(session, seconds_to_next);
}

int macscp_ssh_auth_password(LIBSSH2_SESSION *session, const char *username, const char *password) {
    return libssh2_userauth_password(session, username, password);
}

int macscp_ssh_auth_publickey_fromfile(
    LIBSSH2_SESSION *session,
    const char *username,
    const char *publickey,
    const char *privatekey,
    const char *passphrase
) {
    return libssh2_userauth_publickey_fromfile(session, username, publickey, privatekey, passphrase);
}

int macscp_ssh_auth_agent(LIBSSH2_SESSION *session, const char *username) {
    LIBSSH2_AGENT *agent = libssh2_agent_init(session);
    if (!agent) {
        return -1;
    }
    if (libssh2_agent_connect(agent) != 0) {
        libssh2_agent_free(agent);
        return -2;
    }
    if (libssh2_agent_list_identities(agent) != 0) {
        libssh2_agent_disconnect(agent);
        libssh2_agent_free(agent);
        return -3;
    }
    struct libssh2_agent_publickey *identity = NULL;
    struct libssh2_agent_publickey *prev = NULL;
    int rc = -4;
    while (1) {
        int list_rc = libssh2_agent_get_identity(agent, &identity, prev);
        if (list_rc == 1) {
            break; // end of list
        }
        if (list_rc < 0) {
            rc = list_rc;
            break;
        }
        if (libssh2_agent_userauth(agent, username, identity) == 0) {
            rc = 0;
            break;
        }
        prev = identity;
    }
    libssh2_agent_disconnect(agent);
    libssh2_agent_free(agent);
    return rc;
}

LIBSSH2_SFTP *macscp_sftp_init(LIBSSH2_SESSION *session) {
    return libssh2_sftp_init(session);
}

int macscp_sftp_shutdown(LIBSSH2_SFTP *sftp) {
    return libssh2_sftp_shutdown(sftp);
}

unsigned long macscp_sftp_last_error(LIBSSH2_SFTP *sftp) {
    return libssh2_sftp_last_error(sftp);
}

LIBSSH2_SFTP_HANDLE *macscp_sftp_opendir(LIBSSH2_SFTP *sftp, const char *path) {
    return libssh2_sftp_opendir(sftp, path);
}

int macscp_sftp_readdir(
    LIBSSH2_SFTP_HANDLE *handle,
    char *buffer,
    size_t buffer_maxlen,
    char *longentry,
    size_t longentry_maxlen,
    LIBSSH2_SFTP_ATTRIBUTES *attrs
) {
    return libssh2_sftp_readdir_ex(handle, buffer, buffer_maxlen, longentry, longentry_maxlen, attrs);
}

int macscp_sftp_closedir(LIBSSH2_SFTP_HANDLE *handle) {
    return libssh2_sftp_closedir(handle);
}

LIBSSH2_SFTP_HANDLE *macscp_sftp_open_read(LIBSSH2_SFTP *sftp, const char *path) {
    return libssh2_sftp_open(sftp, path, LIBSSH2_FXF_READ, 0);
}

LIBSSH2_SFTP_HANDLE *macscp_sftp_open_write(LIBSSH2_SFTP *sftp, const char *path, long mode) {
    return libssh2_sftp_open(
        sftp,
        path,
        LIBSSH2_FXF_WRITE | LIBSSH2_FXF_CREAT | LIBSSH2_FXF_TRUNC,
        mode
    );
}

LIBSSH2_SFTP_HANDLE *macscp_sftp_open_resume_write(LIBSSH2_SFTP *sftp, const char *path, long mode) {
    return libssh2_sftp_open(
        sftp,
        path,
        LIBSSH2_FXF_WRITE | LIBSSH2_FXF_CREAT,
        mode
    );
}

void macscp_sftp_seek64(LIBSSH2_SFTP_HANDLE *handle, uint64_t offset) {
    libssh2_sftp_seek64(handle, (libssh2_uint64_t)offset);
}

ssize_t macscp_sftp_read(LIBSSH2_SFTP_HANDLE *handle, char *buffer, size_t buffer_maxlen) {
    return libssh2_sftp_read(handle, buffer, buffer_maxlen);
}

ssize_t macscp_sftp_write(LIBSSH2_SFTP_HANDLE *handle, const char *buffer, size_t count) {
    return libssh2_sftp_write(handle, buffer, count);
}

int macscp_sftp_close(LIBSSH2_SFTP_HANDLE *handle) {
    return libssh2_sftp_close(handle);
}

int macscp_sftp_stat(LIBSSH2_SFTP *sftp, const char *path, LIBSSH2_SFTP_ATTRIBUTES *attrs) {
    return libssh2_sftp_stat(sftp, path, attrs);
}

int macscp_sftp_setstat(LIBSSH2_SFTP *sftp, const char *path, LIBSSH2_SFTP_ATTRIBUTES *attrs) {
    return libssh2_sftp_setstat(sftp, path, attrs);
}

int macscp_sftp_mkdir(LIBSSH2_SFTP *sftp, const char *path, long mode) {
    return libssh2_sftp_mkdir(sftp, path, mode);
}

int macscp_sftp_unlink(LIBSSH2_SFTP *sftp, const char *path) {
    return libssh2_sftp_unlink(sftp, path);
}

int macscp_sftp_rmdir(LIBSSH2_SFTP *sftp, const char *path) {
    return libssh2_sftp_rmdir(sftp, path);
}

int macscp_sftp_rename(LIBSSH2_SFTP *sftp, const char *source, const char *destination) {
    return libssh2_sftp_rename(sftp, source, destination);
}

int macscp_sftp_realpath(LIBSSH2_SFTP *sftp, const char *path, char *target, unsigned int target_len) {
    return libssh2_sftp_realpath(sftp, path, target, target_len);
}

LIBSSH2_CHANNEL *macscp_ssh_open_session(LIBSSH2_SESSION *session) {
    return libssh2_channel_open_session(session);
}

int macscp_ssh_channel_exec(LIBSSH2_CHANNEL *channel, const char *command) {
    return libssh2_channel_exec(channel, command);
}

ssize_t macscp_ssh_channel_read(LIBSSH2_CHANNEL *channel, char *buf, size_t buflen) {
    return libssh2_channel_read(channel, buf, buflen);
}

ssize_t macscp_ssh_channel_read_stderr(LIBSSH2_CHANNEL *channel, char *buf, size_t buflen) {
    return libssh2_channel_read_stderr(channel, buf, buflen);
}

int macscp_ssh_channel_close(LIBSSH2_CHANNEL *channel) {
    return libssh2_channel_close(channel);
}

int macscp_ssh_channel_get_exit_status(LIBSSH2_CHANNEL *channel) {
    return libssh2_channel_get_exit_status(channel);
}

int macscp_ssh_channel_free(LIBSSH2_CHANNEL *channel) {
    return libssh2_channel_free(channel);
}

LIBSSH2_CHANNEL *macscp_scp_recv2(LIBSSH2_SESSION *session, const char *path, libssh2_struct_stat *sb) {
    return libssh2_scp_recv2(session, path, sb);
}

LIBSSH2_CHANNEL *macscp_scp_send64(
    LIBSSH2_SESSION *session,
    const char *path,
    int mode,
    int64_t size,
    time_t mtime,
    time_t atime
) {
    return libssh2_scp_send64(session, path, mode, (libssh2_uint64_t)size, mtime, atime);
}

ssize_t macscp_ssh_channel_write(LIBSSH2_CHANNEL *channel, const char *buf, size_t buflen) {
    return libssh2_channel_write(channel, buf, buflen);
}

int macscp_ssh_channel_send_eof(LIBSSH2_CHANNEL *channel) {
    return libssh2_channel_send_eof(channel);
}

int macscp_ssh_channel_wait_eof(LIBSSH2_CHANNEL *channel) {
    return libssh2_channel_wait_eof(channel);
}

int macscp_ssh_channel_wait_closed(LIBSSH2_CHANNEL *channel) {
    return libssh2_channel_wait_closed(channel);
}

int macscp_sftp_is_dir(unsigned long permissions) {
    return LIBSSH2_SFTP_S_ISDIR(permissions) ? 1 : 0;
}

int macscp_sftp_is_link(unsigned long permissions) {
    return LIBSSH2_SFTP_S_ISLNK(permissions) ? 1 : 0;
}
