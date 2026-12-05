// The side channel from an app's resolver to the player (SFEngine.h): the stream description an
// app attached to the URL it resolved (subtitles, audio language, a video + audio pair), read by the
// player and the web API's streams (SFWebStreams) when they open that URL.
#import "SFEngine.h"
#import "SFMPVEngine.h"

static NSMutableDictionary *gSources;
void SFSetMPVSource(NSURL *forURL, NSDictionary *source) {
    if (!forURL) return;
    @synchronized ([SFMPVEngine class]) {
        if (!gSources) gSources = [NSMutableDictionary new];
        if (source) gSources[forURL.absoluteString] = source; else [gSources removeObjectForKey:forURL.absoluteString];
        if (gSources.count > 200) [gSources removeAllObjects];
    }
}
NSDictionary *SFMPVSourceFor(NSURL *url) {
    if (!url) return nil;
    @synchronized ([SFMPVEngine class]) { return gSources[url.absoluteString]; }
}
