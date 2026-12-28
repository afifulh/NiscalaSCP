#ifndef LIBCURL_BRIDGE_H
#define LIBCURL_BRIDGE_H

#include <curl/curl.h>
#include <stddef.h>
#include <stdint.h>

typedef size_t (*macscp_curl_write_cb)(char *ptr, size_t size, size_t nmemb, void *userdata);
typedef size_t (*macscp_curl_read_cb)(char *ptr, size_t size, size_t nmemb, void *userdata);
typedef int (*macscp_curl_xferinfo_cb)(
    void *clientp,
    curl_off_t dltotal,
    curl_off_t dlnow,
    curl_off_t ultotal,
    curl_off_t ulnow
);

void macscp_curl_global_init(void);
CURL *macscp_curl_init(void);
void macscp_curl_cleanup(CURL *curl);
CURLcode macscp_curl_perform(CURL *curl);
const char *macscp_curl_strerror(CURLcode code);

CURLcode macscp_curl_setopt_string(CURL *curl, CURLoption opt, const char *val);
CURLcode macscp_curl_setopt_long(CURL *curl, CURLoption opt, long val);
CURLcode macscp_curl_setopt_int64(CURL *curl, CURLoption opt, int64_t val);
CURLcode macscp_curl_setopt_pointer(CURL *curl, CURLoption opt, void *val);
CURLcode macscp_curl_setopt_write_cb(CURL *curl, macscp_curl_write_cb cb, void *userdata);
CURLcode macscp_curl_setopt_read_cb(CURL *curl, macscp_curl_read_cb cb, void *userdata);
CURLcode macscp_curl_setopt_xferinfo_cb(CURL *curl, macscp_curl_xferinfo_cb cb, void *userdata);
CURLcode macscp_curl_setopt_slist(CURL *curl, CURLoption opt, struct curl_slist *list);

struct curl_slist *macscp_curl_slist_append(struct curl_slist *list, const char *str);
void macscp_curl_slist_free_all(struct curl_slist *list);

#endif
