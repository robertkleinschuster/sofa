#import "SFIActions.h"
#import "SFIConnection.h"
#import "SFIChoices.h"
#import "SFITv.h"
#import "SFIOffline.h"
#import "SFIPlayback.h"
#import "SFIOpen.h"
#import "SFIStatus.h"
#import "SFIInfo.h"

@implementation SFIActions

+ (UIMenu *)menuFor:(SFIItem *)item here:(NSString *)here from:(UIViewController *)from changed:(void (^)(SFIItem *))changed {
    if (!item.stored && item.kind != SFIItemFolder) return nil;
    SFIOfflineVideo *mine = [SFIOffline.shared videoFor:item];
    NSArray *choices = [SFIChoices choicesFor:item toPhone:!mine || mine.state == SFIOfflineFailed
                                     channels:[SFIInfo.shared app:item.source].channels here:here];
    NSMutableArray *actions = [NSMutableArray array];
    __weak UIViewController *weakFrom = from;
    for (SFIChoice *c in choices) {
        UIAction *a = [UIAction actionWithTitle:c.label image:[UIImage systemImageNamed:c.symbol] identifier:nil handler:^(UIAction *x) {
            UIViewController *f = weakFrom;
            if (f) [self run:c item:item from:f changed:changed];
        }];
        a.subtitle = c.detail;
        if (c.destructive) a.attributes = UIMenuElementAttributesDestructive;
        if (c.kind == SFIChoiceNote) a.attributes = UIMenuElementAttributesDisabled;
        [actions addObject:a];
    }
    return actions.count ? [UIMenu menuWithTitle:@"" children:actions] : nil;
}

+ (void)run:(SFIChoice *)c item:(SFIItem *)item from:(UIViewController *)from changed:(void (^)(SFIItem *))changed {
    switch (c.kind) {
        case SFIChoiceNote: return;
        case SFIChoicePlay: [SFIPlayback.shared play:item fromStart:NO]; return;
        case SFIChoicePlayFromStart: [SFIPlayback.shared play:item fromStart:YES]; return;
        case SFIChoiceToTV: [SFITv play:item from:from at:-1 done:nil]; return;
        case SFIChoiceOpen: [SFIOpen item:item from:from]; return;
        case SFIChoiceOpenShow: [SFIOpen show:item from:from]; return;
        case SFIChoiceToPhone: {
            BOOL onTV = [item.dl.state isEqualToString:@"done"];
            [SFIOffline.shared add:item];
            [self toast:onTV ? @"Wird aufs iPhone geladen." : @"Wird zuerst auf den Fernseher geladen, dann aufs iPhone." from:from];
            return;
        }
        case SFIChoiceMark:
            if (!c.confirmTitle) { [self mark:item choice:c from:from changed:changed]; return; }
            UIAlertController *ask = [UIAlertController alertControllerWithTitle:c.confirmTitle message:c.confirmText preferredStyle:UIAlertControllerStyleAlert];
            [ask addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
            __weak UIViewController *weakFrom = from;
            [ask addAction:[UIAlertAction actionWithTitle:c.confirmYes style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
                UIViewController *f = weakFrom;
                if (f) [self mark:item choice:c from:f changed:changed];
            }]];
            [from presentViewController:ask animated:YES completion:nil];
            return;
    }
}

+ (void)mark:(SFIItem *)item choice:(SFIChoice *)c from:(UIViewController *)from changed:(void (^)(SFIItem *))changed {
    NSMutableDictionary *body = [c.fields mutableCopy];
    body[@"item"] = item.stored;
    __weak UIViewController *weakFrom = from;
    [SFIConnection.shared.api post:@"state" body:body done:^(NSDictionary *json, NSError *error) {
        UIViewController *f = weakFrom;
        if (error) { if (f) [self toast:[SFIAPI messageOf:error] from:f]; return; }
        NSString *message = SFIStr(json[@"message"]) ?: c.done;
        if (message && f) [self toast:message from:f];
        if (c.fields[@"download"]) [SFIStatus.shared refresh];   // the download's progress at once
        changed([SFIItem itemWithJSON:json[@"item"]]);
    }];
}

+ (void)tell:(NSString *)message from:(UIViewController *)from {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [from presentViewController:a animated:YES completion:nil];
}

+ (void)toast:(NSString *)message from:(UIViewController *)from {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [from presentViewController:a animated:YES completion:^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [a dismissViewControllerAnimated:YES completion:nil]; });
    }];
}

@end
