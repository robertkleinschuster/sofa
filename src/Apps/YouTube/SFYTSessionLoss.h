// Whether a lost engine session ends a playback's stream (pure; tests/units/ytsessionloss.m).
// lostSid nil = every session is gone (the page reloaded, the browser restarted) - except a
// playback served from the media store, which never needed the browser (2026-12-08: the idle
// restart reopened a stored video mid-play); with a sid, only that session's playback.
#import <Foundation/Foundation.h>

static inline BOOL SFYTSessionLossEnds(NSDictionary *source, NSString *lostSid) {
    if (lostSid) return [lostSid isEqual:source[@"sid"]];
    return ![source[@"stored"] boolValue];
}
