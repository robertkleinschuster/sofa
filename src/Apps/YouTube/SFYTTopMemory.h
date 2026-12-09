// What a set of processes really uses, from `top -l 1 -s 0 -stats pid,mem` (pure; tests/units/ytmemory.m).
// top's MEM is a process's internal memory - what it allocated and still holds. ps RSS also counts
// pages the allocator gave back but the system has not taken yet (the engine's Firefox is built
// with the system malloc, which keeps them resident) and the shared libxul code once per process:
// 1297 MB RSS against 803 MB in use for the same browser (2026-12-09). top is setuid root, so it
// sees every process of any user.
#import <Foundation/Foundation.h>

/** A top size ("347M+", "9420K", "1.2G-", "0B") in bytes; -1 when it is no size. */
static inline long long SFYTTopSize(NSString *s) {
    NSScanner *sc = [NSScanner scannerWithString:s];
    double v;
    if (![sc scanDouble:&v] || v < 0 || sc.isAtEnd) return -1;
    unichar u = [s characterAtIndex:sc.scanLocation];
    double f = u == 'B' ? 1 : u == 'K' ? 1024 : u == 'M' ? 1048576 : u == 'G' ? 1073741824.0 : u == 'T' ? 1099511627776.0 : -1;
    if (f < 0) return -1;
    NSString *rest = [s substringFromIndex:sc.scanLocation + 1];
    if (rest.length && ![rest isEqualToString:@"+"] && ![rest isEqualToString:@"-"]) return -1;
    return (long long)(v * f);
}

/**
 * The summed MEM of `pids` in top's output (pid then mem per line, headers and other processes
 * skipped), in MB; -1 when any of the pids is missing - a partial sum would understate.
 */
static inline long long SFYTTopMemoryMB(NSString *top, NSSet *pids) {
    long long bytes = 0;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *line in [top componentsSeparatedByString:@"\n"]) {
        NSArray *f = [[line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                      componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        f = [f filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
        if (f.count < 2) continue;
        NSNumber *pid = @([f[0] intValue]);
        if (![f[0] isEqualToString:pid.stringValue] || ![pids containsObject:pid]) continue;
        long long b = SFYTTopSize(f[1]);
        if (b < 0) return -1;
        bytes += b;
        [seen addObject:pid];
    }
    return seen.count == pids.count && pids.count ? bytes / 1048576 : -1;
}
