#import "SFIAppSection.h"
#import "SFIUpdates.h"
#import "SFITheme.h"

typedef NS_ENUM(NSInteger, SFIAppRow) { SFIAppRowInstalled, SFIAppRowExpiry, SFIAppRowAvailable, SFIAppRowInstall };

@implementation SFIAppSection

- (NSArray *)list {
    SFIUpdates *u = SFIUpdates.shared;
    NSMutableArray *l = [@[@(SFIAppRowInstalled)] mutableCopy];
    if (u.expiry) [l addObject:@(SFIAppRowExpiry)];
    if (u.check.state == DPUpdateAvailable) [l addObjectsFromArray:@[@(SFIAppRowAvailable), @(SFIAppRowInstall)]];
    return l;
}

- (NSInteger)rows { return (NSInteger)[self list].count; }
- (NSString *)header { return @"App"; }

- (NSString *)footer {
    SFIUpdates *u = SFIUpdates.shared;
    DPUpdateCheck *c = u.check;
    NSString *state = nil;
    switch (c.state) {
        case DPUpdateOff: break;   // no portal built in: nothing to say about updates
        case DPUpdateUnknown: state = c.asking ? @"Suche nach einer neuen Version …" : c.message; break;
        case DPUpdateCurrent: state = @"Diese Version ist die neueste."; break;
        case DPUpdateAvailable: state = c.published.notes; break;
        case DPUpdateNotPublished: state = @"Für diese App ist im Portal keine Version veröffentlicht."; break;
        case DPUpdateRefused: state = c.message; break;
    }
    NSString *expiry = u.expiryText;
    if (expiry && c.state != DPUpdateAvailable) expiry = [expiry stringByAppendingString:@" Auf dem Mac muss eine neue Version veröffentlicht werden."];
    NSMutableArray *parts = [NSMutableArray array];
    if (expiry) [parts addObject:expiry];
    if (state.length) [parts addObject:state];
    return parts.count ? [parts componentsJoinedByString:@"\n\n"] : nil;
}

- (UITableViewCell *)cellAt:(NSInteger)row {
    SFIUpdates *u = SFIUpdates.shared;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *t = [UIListContentConfiguration valueCellConfiguration];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    switch ((SFIAppRow)[[self list][(NSUInteger)row] integerValue]) {
        case SFIAppRowInstalled:
            t.text = @"Installiert";
            t.secondaryText = [u versionText:u.installedVersion build:u.installedBuild];
            break;
        case SFIAppRowExpiry: {
            NSDateFormatter *f = [NSDateFormatter new];
            f.locale = [NSLocale localeWithLocaleIdentifier:@"de_DE"];
            f.dateStyle = NSDateFormatterLongStyle;
            t.text = @"Gültig bis";
            t.secondaryText = [f stringFromDate:u.expiry];
            if (u.expiresSoon) t.secondaryTextProperties.color = SFITheme.home.progress;
            break;
        }
        case SFIAppRowAvailable:
            t.text = @"Verfügbar";
            t.secondaryText = [u versionText:u.check.published.version build:u.check.published.build];
            break;
        case SFIAppRowInstall:
            t = cell.defaultContentConfiguration;
            t.text = @"Aktualisieren";
            t.textProperties.color = SFITheme.home.accent;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            break;
    }
    cell.contentConfiguration = t;
    return cell;
}

- (BOOL)selectable:(NSInteger)row {
    return [[self list][(NSUInteger)row] integerValue] == SFIAppRowInstall;
}

- (void)select:(NSInteger)row from:(UIViewController *)from {
    if ([self selectable:row]) [SFIUpdates.shared installFrom:from];
}

@end
