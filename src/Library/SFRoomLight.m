#import "SFRoomLight.h"
#import <IOKit/IOKitLib.h>

static const double kRawPerLux = 16384;   // 2^14 (SFRoomLight.h)

NSNumber *SFRoomLux(void) {
    static io_connect_t conn;   // opened once, kept (callers are serialized)
    static BOOL none;           // no sensor on this Mac: not looked for again
    if (none) return nil;
    if (!conn) {
        io_service_t s = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("AppleLMUController"));
        if (!s) { none = YES; return nil; }
        kern_return_t kr = IOServiceOpen(s, mach_task_self(), 0, &conn);
        IOObjectRelease(s);
        if (kr != KERN_SUCCESS) { conn = 0; return nil; }
    }
    uint64_t ch[2] = {0, 0};
    uint32_t n = 2;
    kern_return_t kr = IOConnectCallMethod(conn, 0, NULL, 0, NULL, 0, ch, &n, NULL, NULL);
    if (kr != KERN_SUCCESS || n < 1) {   // the connection may be gone (driver restarted): open anew next time
        IOServiceClose(conn); conn = 0;
        return nil;
    }
    double raw = n >= 2 ? (ch[0] + ch[1]) / 2.0 : ch[0];   // the two channels (equal on the iMac): their mean
    return @(raw / kRawPerLux);
}
