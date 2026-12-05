// SFWebStreams - a live channel through Sofa's own live presentation (SFLiveTranscode, docs/streaming.md
// "Lives"): for a client decoding AV1 the channel's variant up to 720 lines (the AV1 cap; 720p50 encodes
// at 2.4-2.9x real time here, 1080p50 scaled down only at 1.8-2.3x - measured 2026-12-05) and its default
// audio rendition become AV1 + the AAC copied. Whatever can't be leaves the channel's own stream as before.
#import "SFWebStreams+Private.h"
#import "SFLoopbackClient.h"
#import "SFHLSPlaylist.h"
#import "SFAVInput.h"

static const NSTimeInterval kPlaylistTimeout = 30;   // the media proxy fetches the playlist from the source
// The job begins this far before the live end: the player's three 4-s segments (SFLiveTranscode) are made
// at once - at 2-3x real time - instead of in real time, 12 s (docs/streaming.md "Lives": start, latency)
static const double kBacklog = 12;

@implementation SFWebStreams (Live)

- (void)segmentLive:(SFWebStream *)s formats:(NSSet *)formats done:(void (^)(BOOL))done {
    SFBackground(^{
        NSInteger status = 0;
        NSArray *tracks = [self hlsTracksOf:s maxHeight:[SFWebTranscode maxHeightFor:@"av01"] status:&status];
        // how many of the variant's segments from its end: the backlog, and the one after it (a segment
        // is made once the packet after it is read)
        SFLoopbackResponse *r = tracks.count ? [SFLoopbackClient get:[NSURL URLWithString:tracks[0]] range:nil timeout:kPlaylistTimeout] : nil;
        NSString *media = r.status == 200 && r.body ? [[NSString alloc] initWithData:r.body encoding:NSUTF8StringEncoding] : nil;
        int back = media ? SFHLSSegmentsFromEnd(media, kBacklog) + 1 : 0;
        NSArray *ladder = nil;
        BOOL asIs = NO;
        NSString *why = nil;
        SFAVInputPool *pool = [SFAVInputPool new];
        pool.liveStart = back;
        if (back > 1) ladder = [SFWebTranscode planLive:tracks[0] audio:tracks.count > 1 ? tracks[1] : nil formats:formats pool:pool asIs:&asIs error:&why];
        else why = [NSString stringWithFormat:@"its playlist answered %ld", (long)(r ? r.status : status)];
        SFMain(^{
            void (^asItIs)(NSString *) = ^(NSString *reason) {
                [pool drain];
                if (reason) SFLog(@"web: %@ live as it is (%@)", s.item.identifier, reason);
                done(NO);
            };
            if (!ladder) { asItIs(asIs ? nil : why); return; }
            NSString *refused = nil;
            SFLiveTranscode *t = [SFLiveTranscode sessionWithRenditions:ladder stream:s.identifier device:s.device error:&refused];
            if (!t) { asItIs(refused); return; }
            [t startWithDone:^(NSString *failure) {
                if (failure) { [t close]; asItIs(failure); return; }
                s.kind = SFWebStreamLive;
                s.liveTranscode = t;
                done(YES);
            }];
        });
    });
}
@end
