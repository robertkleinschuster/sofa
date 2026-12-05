#import "SFIActions.h"
#import "SFIAccount.h"
#import "SFITv.h"
#import "SFIOffline.h"

@implementation SFIActions

+ (UIMenu *)menuFor:(SFIItem *)item from:(UIViewController *)from changed:(void (^)(SFIItem *))changed {
    if (!item.stored) return nil;
    NSMutableArray *a = [NSMutableArray array];
    __weak UIViewController *weakFrom = from;
    UIAction *(^act)(NSString *, NSString *, NSDictionary *) = ^UIAction *(NSString *title, NSString *icon, NSDictionary *fields) {
        return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:icon] identifier:nil handler:^(UIAction *x) {
            UIViewController *f = weakFrom;
            if (f) [self mark:item fields:fields from:f changed:changed];
        }];
    };
    BOOL playable = item.kind == SFIItemVideo || item.kind == SFIItemLive;
    if (playable) [a addObject:[UIAction actionWithTitle:@"Auf dem Fernseher abspielen" image:[UIImage systemImageNamed:@"tv"] identifier:nil handler:^(UIAction *x) {
        UIViewController *f = weakFrom;
        if (f) [SFITv play:item from:f at:-1];
    }]];
    if (item.kind == SFIItemVideo) {
        [a addObject:item.later ? act(@"Aus „Später ansehen“ entfernen", @"bookmark.slash", @{@"later": @NO})
                                : act(@"Später ansehen", @"bookmark", @{@"later": @YES})];
        [a addObject:item.watched ? act(@"Als nicht gesehen markieren", @"eye.slash", @{@"watched": @NO})
                                  : act(@"Als gesehen markieren", @"eye", @{@"watched": @YES})];
        if (item.progress > 0) [a addObject:act(@"Aus „Weiterschauen“ entfernen", @"xmark.circle", @{@"forget": @YES})];
        SFIOfflineVideo *mine = [SFIOffline.shared videoFor:item];
        if (!mine || mine.state == SFIOfflineFailed)
            [a addObject:[UIAction actionWithTitle:@"Aufs iPhone laden" image:[UIImage systemImageNamed:@"iphone.and.arrow.forward"] identifier:nil handler:^(UIAction *x) {
                [SFIOffline.shared add:item];
                UIViewController *f = weakFrom;
                if (f) [self toast:item.dl.state && [item.dl.state isEqualToString:@"done"] ? @"Wird aufs iPhone geladen." : @"Wird zuerst auf den Fernseher geladen, dann aufs iPhone." from:f];
            }]];
        NSString *dl = item.dl.state;
        if (!dl || [dl isEqualToString:@"none"] || [dl isEqualToString:@"failed"])
            [a addObject:act(@"Auf dem Fernseher herunterladen", @"arrow.down.circle", @{@"download": @YES})];
    }
    if (item.kind == SFIItemFolder && (item.showRef || item.following))
        [a addObject:item.following ? act(@"Nicht mehr folgen", @"star.slash", @{@"follow": @NO}) : act(@"Folgen", @"star", @{@"follow": @YES})];
    return a.count ? [UIMenu menuWithTitle:item.title ?: @"" children:a] : nil;
}

+ (void)mark:(SFIItem *)item fields:(NSDictionary *)fields from:(UIViewController *)from changed:(void (^)(SFIItem *))changed {
    NSMutableDictionary *body = [fields mutableCopy];
    body[@"item"] = item.stored;
    __weak UIViewController *weakFrom = from;
    [SFIAccount.shared.api post:@"mark" body:body done:^(NSDictionary *json, NSError *error) {
        UIViewController *f = weakFrom;
        if (error) { if (f) [self toast:[SFIAPI messageOf:error] from:f]; return; }
        NSString *message = SFIStr(json[@"message"]);
        if (message && f) [self toast:message from:f];
        changed([SFIItem itemWithJSON:json[@"item"]]);
    }];
}

+ (void)toast:(NSString *)message from:(UIViewController *)from {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [from presentViewController:a animated:YES completion:^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [a dismissViewControllerAnimated:YES completion:nil]; });
    }];
}

@end
