#import "SFITv.h"
#import "SFIConnection.h"
#import "SFIStatus.h"
#import "SFIActions.h"

@implementation SFITv

+ (void)play:(SFIItem *)item from:(UIViewController *)from at:(double)at done:(void (^)(BOOL))done {
    [self play:item from:from at:at replace:NO done:done];
}

+ (void)play:(SFIItem *)item from:(UIViewController *)from at:(double)at replace:(BOOL)replace done:(void (^)(BOOL))done {
    if (!item.stored) { if (done) done(NO); return; }
    NSMutableDictionary *body = [@{@"item": item.stored} mutableCopy];
    if (at >= 0) body[@"at"] = @(at);
    if (replace) body[@"replace"] = @YES;
    __weak UIViewController *weakFrom = from;
    [SFIConnection.shared.api post:@"tv/play" body:body done:^(NSDictionary *json, NSError *error) {
        UIViewController *f = weakFrom;
        if (!f) { if (done) done(!error); return; }
        if ([[SFIAPI codeOf:error] isEqualToString:SFITvBusy]) {
            NSString *other = SFIStr(SFIDict(error.userInfo[SFIErrorBodyKey][@"busy"])[@"title"]);
            NSString *q = other ? [NSString stringWithFormat:@"Am Fernseher läuft gerade „%@“.", other] : @"Am Fernseher läuft gerade ein anderes Video.";
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Ersetzen?" message:q preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"Ersetzen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self play:item from:f at:at replace:YES done:done]; }]];
            [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) { if (done) done(NO); }]];
            [f presentViewController:a animated:YES completion:nil];
            return;
        }
        if (error) { [SFIActions toast:[SFIAPI messageOf:error] from:f]; if (done) done(NO); return; }
        [SFIStatus.shared refresh];
        if (done) done(YES);
        else [SFIActions toast:SFINum(json[@"already"]).boolValue ? @"Läuft schon auf dem Fernseher." : @"Läuft auf dem Fernseher." from:f];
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

+ (void)seek:(double)position from:(UIViewController *)from done:(void (^)(SFITvState *))done {
    __weak UIViewController *weakFrom = from;
    [SFIConnection.shared.api post:@"tv/control" body:@{@"action": @"seek", @"position": @(MAX(0, position))} done:^(NSDictionary *json, NSError *error) {
        UIViewController *f = weakFrom;
        if (error && f) [SFIActions toast:[SFIAPI messageOf:error] from:f];
        done(error ? nil : [SFITvState stateWithJSON:SFIDict(json)[@"tv"]]);
        [SFIStatus.shared refresh];
    }];
}

+ (void)press:(NSString *)key from:(UIViewController *)from {
    __weak UIViewController *weakFrom = from;
    [SFIConnection.shared.api post:@"tv/remote" body:@{@"key": key} done:^(id json, NSError *error) {
        UIViewController *f = weakFrom;
        if (error && f) [SFIActions toast:[SFIAPI messageOf:error] from:f];
    }];
}

@end
