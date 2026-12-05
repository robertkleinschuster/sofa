#import "SFITv.h"
#import "SFIConnection.h"
#import "SFIStatus.h"
#import "SFIActions.h"

@implementation SFITv

+ (void)play:(SFIItem *)item from:(UIViewController *)from at:(double)at {
    [self play:item from:from at:at replace:NO];
}

+ (void)play:(SFIItem *)item from:(UIViewController *)from at:(double)at replace:(BOOL)replace {
    if (!item.stored) return;
    NSMutableDictionary *body = [@{@"item": item.stored} mutableCopy];
    if (at >= 0) body[@"at"] = @(at);
    if (replace) body[@"replace"] = @YES;
    __weak UIViewController *weakFrom = from;
    [SFIConnection.shared.api post:@"tv/play" body:body done:^(NSDictionary *json, NSError *error) {
        UIViewController *f = weakFrom;
        if (!f) return;
        if ([[SFIAPI codeOf:error] isEqualToString:SFITvBusy]) {
            NSString *other = SFIStr(SFIDict(error.userInfo[SFIErrorBodyKey][@"busy"])[@"title"]);
            NSString *q = other ? [NSString stringWithFormat:@"Am Fernseher läuft gerade „%@“.", other] : @"Am Fernseher läuft gerade ein anderes Video.";
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Ersetzen?" message:q preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"Ersetzen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self play:item from:f at:at replace:YES]; }]];
            [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
            [f presentViewController:a animated:YES completion:nil];
            return;
        }
        if (error) { [SFIActions toast:[SFIAPI messageOf:error] from:f]; return; }
        [SFIStatus.shared refresh];
        [SFIActions toast:SFINum(json[@"already"]).boolValue ? @"Läuft schon auf dem Fernseher." : @"Läuft auf dem Fernseher." from:f];
    }];
}

+ (void)control:(NSString *)action from:(UIViewController *)from {
    __weak UIViewController *weakFrom = from;
    [SFIConnection.shared.api post:@"tv/control" body:@{@"action": action} done:^(id json, NSError *error) {
        UIViewController *f = weakFrom;
        if (error && f) [SFIActions toast:[SFIAPI messageOf:error] from:f];
        [SFIStatus.shared refresh];
    }];
}

@end
