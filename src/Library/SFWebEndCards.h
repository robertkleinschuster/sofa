// SFWebEndCards - a stream's end cards for the web API's client (api/openapi.yaml `EndCard`, feature
// `end-cards`): the generic end cards an app puts into its stream description (SFApp.h "endCards", as
// the TV's player reads them - SFPlayerScreen+Endscreen.m) with what a tap on each does, as an item the
// client already knows how to open: a video to play (the owning app's itemForRef:), a playlist's page
// (its listLoader:, behind a page handle), a channel's show page, the channel to follow (a folder with
// `following`). Elements the client could not act on (no app for the ref, no way to open it, no size)
// are left out - as the TV leaves them out. Main thread (page handles, follows).
#import "SFModel.h"

@interface SFWebEndCards : NSObject
// The API's EndCard list for a stream description's "endCards"; nil when there are none
+ (NSArray *)cardsFrom:(id)endCards;
@end
