// The mpv core of a player (SFMPVEngine): created with Sofa's options, its properties observed.
#import <Foundation/Foundation.h>
#include <mpv/client.h>

// the observed properties' reply ids (SFMPVEngine's event loop tells them apart)
enum { kPropTime = 1, kPropDuration, kPropPause, kPropCacheWait, kPropEOF, kPropCacheTime,
       kPropTracks, kPropVOConfigured, kPropWidth, kPropHeight };

// Created, configured and initialized - call it off the main thread; NULL if mpv cannot start.
mpv_handle *SFMPVCreateCore(void);
