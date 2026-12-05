#import "SFIOpen.h"
#import "SFIPageScreen.h"
#import "SFIPlayer.h"

@implementation SFIOpen

+ (void)item:(SFIItem *)item from:(UIViewController *)from {
    UINavigationController *nav = from.navigationController;
    switch (item.kind) {
        case SFIItemVideo:
        case SFIItemLive:
            [SFIPlayer play:item from:from];
            return;
        case SFIItemFolder:
            if (item.page) [nav pushViewController:[[SFIPageScreen alloc] initWithPath:[@"page/" stringByAppendingString:item.page] query:nil title:item.title] animated:YES];
            else if (item.showRef ?: item.itemID) {
                NSMutableDictionary *q = [@{@"ref": item.showRef ?: item.itemID} mutableCopy];
                if (item.title) q[@"title"] = item.title;
                [nav pushViewController:[[SFIPageScreen alloc] initWithPath:@"show" query:q title:item.title] animated:YES];
            }
            return;
        case SFIItemAction:
            if ([item.open isEqualToString:@"app"] && item.arg)
                [nav pushViewController:[[SFIPageScreen alloc] initWithPath:[@"app/" stringByAppendingString:item.arg] query:nil title:item.title] animated:YES];
            return;
    }
}

@end
