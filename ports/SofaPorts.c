// SofaPorts - the standard ports for Sofa (docs/ios.md "Distribution"): on macOS 10.9 only root may
// listen below 1024, and Sofa runs as its user. launchd (root) opens 443 and 80 for this job
// (de.sofa.ports, tools/standard-ports) and hands the listening sockets to it, running as Sofa's user;
// this hands them on to Sofa: whoever connects to ~/Library/Caches/Sofa/ports.sock (0600, only this
// user) gets every socket (SCM_RIGHTS). Sofa listens on them as on its own port - the tailnet filter,
// TLS or the redirect to https are Sofa's. No root code of its own; nothing else.
#include <launch.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <pwd.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>

#define MAX_FDS 8

static int collect(launch_data_t sockets, const char *key, int *fds, int n) {
    launch_data_t arr = launch_data_dict_lookup(sockets, key);
    if (!arr || launch_data_get_type(arr) != LAUNCH_DATA_ARRAY) return n;
    for (size_t i = 0; i < launch_data_array_get_count(arr) && n < MAX_FDS; i++) {
        launch_data_t s = launch_data_array_get_index(arr, i);
        if (launch_data_get_type(s) == LAUNCH_DATA_FD) fds[n++] = launch_data_get_fd(s);
    }
    return n;
}

int main(void) {
    launch_data_t req = launch_data_new_string(LAUNCH_KEY_CHECKIN), resp = launch_msg(req);
    launch_data_free(req);
    if (!resp || launch_data_get_type(resp) != LAUNCH_DATA_DICTIONARY) { fprintf(stderr, "SofaPorts: not started by launchd\n"); return 1; }
    launch_data_t sockets = launch_data_dict_lookup(resp, LAUNCH_JOBKEY_SOCKETS);
    int fds[MAX_FDS], n = 0;
    if (sockets) { n = collect(sockets, "https", fds, n); n = collect(sockets, "http", fds, n); }
    if (n == 0) { fprintf(stderr, "SofaPorts: launchd gave no sockets\n"); return 1; }

    struct passwd *pw = getpwuid(getuid());
    if (!pw) return 1;
    char dir[512], path[600];
    snprintf(dir, sizeof dir, "%s/Library/Caches/Sofa", pw->pw_dir);
    mkdir(dir, 0700);
    snprintf(path, sizeof path, "%s/ports.sock", dir);
    struct sockaddr_un sa = {0};
    if (strlen(path) >= sizeof sa.sun_path) return 1;
    sa.sun_family = AF_UNIX;
    strcpy(sa.sun_path, path);
    int l = socket(AF_UNIX, SOCK_STREAM, 0);
    unlink(path);
    mode_t old = umask(077);
    if (l < 0 || bind(l, (struct sockaddr *)&sa, sizeof sa) != 0 || listen(l, 4) != 0) { fprintf(stderr, "SofaPorts: %s: %s\n", path, strerror(errno)); return 1; }
    umask(old);
    fprintf(stderr, "SofaPorts: %d sockets for Sofa at %s\n", n, path);

    for (;;) {
        int c = accept(l, NULL, NULL);
        if (c < 0) { if (errno == EINTR) continue; return 1; }
        char count = (char)n;
        struct iovec iov = { &count, 1 };
        char control[CMSG_SPACE(sizeof(int) * MAX_FDS)];
        memset(control, 0, sizeof control);
        struct msghdr m = {0};
        m.msg_iov = &iov; m.msg_iovlen = 1;
        m.msg_control = control; m.msg_controllen = CMSG_SPACE(sizeof(int) * n);
        struct cmsghdr *cm = CMSG_FIRSTHDR(&m);
        cm->cmsg_level = SOL_SOCKET; cm->cmsg_type = SCM_RIGHTS; cm->cmsg_len = CMSG_LEN(sizeof(int) * n);
        memcpy(CMSG_DATA(cm), fds, sizeof(int) * n);
        if (sendmsg(c, &m, 0) < 0) fprintf(stderr, "SofaPorts: sendmsg: %s\n", strerror(errno));
        close(c);
    }
}
