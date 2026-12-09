// The engine browser's memory is what top says its processes use, not their resident size
// (2026-12-09: 1297 MB resident, 803 MB in use). SFYTTopMemory.h parses `top -l 1 -s 0 -stats pid,mem`.
#import "../../src/Apps/YouTube/SFYTTopMemory.h"
BOOL SFDevMode = YES;   // (the units harness links SFCore)
static int bad = 0;
static void expect(BOOL c, const char *what) { printf("%s %s\n", c ? "ok  " : "FAIL", what); if (!c) bad++; }

int main(void) {
    @autoreleasepool {
        expect(SFYTTopSize(@"347M+") == 347LL * 1048576, "347M+");
        expect(SFYTTopSize(@"9420K") == 9420LL * 1024, "9420K");
        expect(SFYTTopSize(@"1.5G-") == 1536LL * 1048576, "1.5G-");
        expect(SFYTTopSize(@"0B") == 0, "0B");
        expect(SFYTTopSize(@"MEM") == -1 && SFYTTopSize(@"12") == -1 && SFYTTopSize(@"12Mx") == -1, "no size");
        // a real sample (headers, other processes, the browser's 8)
        NSString *top = @"Processes: 231 total, 3 running, 228 sleeping, 1101 threads\n"
            "PhysMem: 15G used (2116M wired), 1004M unused.\n\n"
            "PID    MEM    \n"
            "56888  15M+   \n6158   10M+   \n6143   33M+   \n6123   21M+   \n6122   347M+  \n"
            "6094   123M+  \n6092   10M+   \n6069   244M+  \n1      12M    \n999    1.2G   \n";
        NSSet *ff = [NSSet setWithArray:@[@56888, @6158, @6143, @6123, @6122, @6094, @6092, @6069]];
        expect(SFYTTopMemoryMB(top, ff) == 803, "the browser's processes summed, the others not");
        expect(SFYTTopMemoryMB(top, [ff setByAddingObject:@4242]) == -1, "a process missing: no partial sum");
        expect(SFYTTopMemoryMB(nil, ff) == -1 && SFYTTopMemoryMB(top, [NSSet set]) == -1, "no output, no processes");
        // the live tool on this machine: launchd (pid 1) is always there
        NSTask *t = [NSTask new];
        t.launchPath = @"/usr/bin/top";
        t.arguments = @[@"-l", @"1", @"-s", @"0", @"-stats", @"pid,mem"];
        NSPipe *p = [NSPipe pipe];
        t.standardOutput = p;
        [t launch];
        NSString *live = [[NSString alloc] initWithData:[p.fileHandleForReading readDataToEndOfFile] encoding:NSUTF8StringEncoding];
        [t waitUntilExit];
        expect(SFYTTopMemoryMB(live, [NSSet setWithObject:@1]) >= 0, "the system's top is understood");
    }
    return bad ? 1 : 0;
}
