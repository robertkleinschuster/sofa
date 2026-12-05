// SFITimeline - a playback's time as the viewer sees it (the phone's player and the TV remote alike):
// the clock texts as the TV writes them, the remaining time and "Endet um", a seek target kept inside
// the video, and the TV's position counted on from a status answer - the phone interpolates between
// answers instead of asking more often (docs/api.md "The TV"). Foundation only (Core layer, unit-tested).
#import "SFICompat.h"
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

extern const double SFIEndMargin;   // a seek stops this short of the end (as the TV's: the end would end it)

NSString *SFIClockText(double seconds);                        // 1:02:03, 4:05 (negative as 0:00)
NSString *SFIRemainingText(double position, double duration);  // "−4:05"
// "Endet um 21:14" for what is left, from `now` (the device's time zone)
NSString *SFIEndsAtText(double remaining, NSDate *now);
// from + delta, inside [0, duration - SFIEndMargin]; duration <= 0: unknown, only >= 0
double SFISeekTarget(double from, double delta, double duration);

// The TV's position between status answers: what the answer said, counted on in real time while the TV
// plays (state `playing`), never past the end. `uptime` is a monotonic clock (NSProcessInfo systemUptime).
@interface SFITvClock : NSObject
+ (instancetype)clockWithState:(SFITvState *)state at:(NSTimeInterval)uptime;
// the same clock from another position (a seek sent from here, before the TV confirms it)
- (instancetype)clockAtPosition:(double)position at:(NSTimeInterval)uptime;
@property (nonatomic, readonly) SFITvState *state;
@property (nonatomic, readonly) BOOL running;                  // playing: the position moves
- (double)positionAt:(NSTimeInterval)uptime;
@end

NS_ASSUME_NONNULL_END
