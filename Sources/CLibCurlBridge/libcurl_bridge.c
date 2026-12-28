#include "libcurl_bridge.h"

void macscp_curl_global_init(void) {
    curl_global_init(CURL_GLOBAL_DEFAULT);
}

CURL *macscp_curl_init(void) {
    return curl_easy_init();
}

void macscp_curl_cleanup(CURL *curl) {
    curl_easy_cleanup(curl);
}

CURLcode macscp_curl_perform(CURL *curl) {
    return curl_easy_perform(curl);
}

const char *macscp_curl_strerror(CURLcode code) {
    return curl_easy_strerror(code);
}

CURLcode macscp_curl_setopt_string(CURL *curl, CURLoption opt, const char *val) {
    return curl_easy_setopt(curl, opt, val);
}

CURLcode macscp_curl_setopt_long(CURL *curl, CURLoption opt, long val) {
    return curl_easy_setopt(curl, opt, val);
}

CURLcode macscp_curl_setopt_int64(CURL *curl, CURLoption opt, int64_t val) {
    return curl_easy_setopt(curl, opt, (curl_off_t)val);
}

CURLcode macscp_curl_setopt_pointer(CURL *curl, CURLoption opt, void *val) {
    return curl_easy_setopt(curl, opt, val);
}

CURLcode macscp_curl_setopt_write_cb(CURL *curl, macscp_curl_write_cb cb, void *userdata) {
    CURLcode rc = curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, cb);
    if (rc != CURLE_OK) return rc;
    return curl_easy_setopt(curl, CURLOPT_WRITEDATA, userdata);
}

CURLcode macscp_curl_setopt_read_cb(CURL *curl, macscp_curl_read_cb cb, void *userdata) {
    CURLcode rc = curl_easy_setopt(curl, CURLOPT_READFUNCTION, cb);
    if (rc != CURLE_OK) return rc;
    return curl_easy_setopt(curl, CURLOPT_READDATA, userdata);
}

CURLcode macscp_curl_setopt_xferinfo_cb(CURL *curl, macscp_curl_xferinfo_cb cb, void *userdata) {
    CURLcode rc = curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, cb);
    if (rc != CURLE_OK) return rc;
    rc = curl_easy_setopt(curl, CURLOPT_XFERINFODATA, userdata);
    if (rc != CURLE_OK) return rc;
    return curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
}

CURLcode macscp_curl_setopt_slist(CURL *curl, CURLoption opt, struct curl_slist *list) {
    return curl_easy_setopt(curl, opt, list);
}

struct curl_slist *macscp_curl_slist_append(struct curl_slist *list, const char *str) {
    return curl_slist_append(list, str);
}

void macscp_curl_slist_free_all(struct curl_slist *list) {
    curl_slist_free_all(list);
}
