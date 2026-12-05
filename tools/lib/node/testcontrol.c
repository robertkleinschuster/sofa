// testcontrol - Tailscale's own test control server (libtstestcontrol, port devel/libtailscale) with a
// DERP and STUN server on 127.0.0.1, for tools/test-node: a tailnet of its own on this Mac, nothing
// goes to Tailscale. Prints the control URL, runs until stdin closes.
#include <stdio.h>
#include <unistd.h>
#include <tstestcontrol.h>

int main(void) {
    char url[256] = {0};
    if (run_control(url, sizeof url) != 0) { fprintf(stderr, "testcontrol: cannot start\n"); return 1; }
    printf("%s\n", url);
    fflush(stdout);
    char b;
    while (read(0, &b, 1) > 0) {}
    stop_control();
    return 0;
}
