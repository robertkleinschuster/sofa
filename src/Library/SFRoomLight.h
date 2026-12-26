// SFRoomLight - how bright the room is: the iMac's ambient light sensor in lux. AppleLMUController
// (AppleSMCLMU.kext) answers IOConnectCallMethod selector 0 with its two channels' raw values; lux is a
// channel / 2^14 - the driver's own conversion: its HID plugin publishes exactly that as the service's
// "CurrentLuxValue" (raw 340756 -> 20.7980957 lux, measured 2026-12-26 on the iMac12,2). The plugin's
// value is not read itself: it moves only after a change of about a fifth (its "Lux Threshold"), the
// raw channels follow the light at once. nil when the Mac has no sensor or it can't be read. Any thread
// (one at a time).
#import <Foundation/Foundation.h>

NSNumber *SFRoomLux(void);
