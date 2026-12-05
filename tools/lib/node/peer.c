// peer - a device in tools/test-node's test tailnet (libtailscale): logs in at the control URL with its
// own state, then offers a SOCKS5 proxy on 127.0.0.1 into that tailnet (tailscale_loopback), so curl
// reaches Sofa's node as this device would. Prints "<its tailnet address> socks5://tsnet:<cred>@<addr>",
// runs until stdin closes.
//   peer CONTROL_URL STATE_DIR HOSTNAME [TAGS]   (TAGS: "tag:x,tag:y" - a tagged device, owned by nobody)
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <tailscale.h>

static int fail(tailscale ts, const char *what) {
    char err[512] = {0};
    tailscale_errmsg(ts, err, sizeof err);
    fprintf(stderr, "peer: %s: %s\n", what, err);
    return 1;
}

int main(int argc, char **argv) {
    if (argc != 4 && argc != 5) { fprintf(stderr, "usage: peer CONTROL_URL STATE_DIR HOSTNAME [TAGS]\n"); return 2; }
    tailscale ts = tailscale_new();
    tailscale_set_no_logs_no_support();
    if (tailscale_set_control_url(ts, argv[1]) || tailscale_set_dir(ts, argv[2]) || tailscale_set_hostname(ts, argv[3])
        || tailscale_set_logfd(ts, -1) || (argc == 5 && tailscale_set_advertise_tags(ts, argv[4]))) return fail(ts, "configure");
    if (tailscale_up(ts) != 0) return fail(ts, "up");
    char ips[256] = {0}, addr[128] = {0}, proxy[33] = {0}, local[33] = {0};
    if (tailscale_getips(ts, ips, sizeof ips) != 0) return fail(ts, "ips");
    if (tailscale_loopback(ts, addr, sizeof addr, proxy, local) != 0) return fail(ts, "loopback");
    char *comma = strchr(ips, ',');
    if (comma) *comma = 0;
    printf("%s socks5://tsnet:%s@%s\n", ips, proxy, addr);
    fflush(stdout);
    char b;
    while (read(0, &b, 1) > 0) {}
    tailscale_close(ts);
    return 0;
}
