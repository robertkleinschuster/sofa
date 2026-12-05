#import "SFIOpen.h"
#import "SFIPageScreen.h"
#import "SFIPlayback.h"
#import "SFIActions.h"
#import "SFISearchScreen.h"

@implementation SFIOpen

+ (void)item:(SFIItem *)item from:(UIViewController *)from {
    UINavigationController *nav = from.navigationController;
    switch (item.kind) {
        case SFIItemVideo:
        case SFIItemLive:
            if (item.drm) { [SFIActions tell:@"Dieses Video ist kopiergeschützt (DRM) und lässt sich mit Sofa nicht abspielen." from:from]; return; }
            [SFIPlayback.shared play:item fromStart:NO];
            return;
        case SFIItemFolder:
            if (item.page) [nav pushViewController:[[SFIPageScreen alloc] initWithPath:[@"page/" stringByAppendingString:item.page] query:nil title:item.title theme:item.theme] animated:YES];
            else [self show:item from:from];
            return;
        case SFIItemAction:
            if ([item.open isEqualToString:@"app"] && item.arg)
                [nav pushViewController:[[SFIPageScreen alloc] initWithPath:[@"app/" stringByAppendingString:item.arg] query:nil title:item.title theme:item.arg] animated:YES];
            else if ([item.open isEqualToString:@"search"]) {
                SFISearchScreen *s = [SFISearchScreen new];
                s.appID = item.arg;
                [nav pushViewController:s animated:YES];
            }
            return;
    }
}

// GET /show?ref= - a folder's show, or the show a video belongs to
+ (void)show:(SFIItem *)item from:(UIViewController *)from {
    NSString *ref = item.showRef ?: (item.kind == SFIItemFolder ? item.itemID : nil);
    if (!ref) return;
    NSString *title = item.kind == SFIItemFolder ? item.title : nil;
    NSMutableDictionary *q = [@{@"ref": ref} mutableCopy];
    if (title) q[@"title"] = title;
    [from.navigationController pushViewController:[[SFIPageScreen alloc] initWithPath:@"show" query:q title:title theme:item.theme] animated:YES];
}

@end
