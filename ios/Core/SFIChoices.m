#import "SFIChoices.h"

@interface SFIChoice ()
@property (nonatomic, readwrite) SFIChoiceKind kind;
@property (nonatomic, readwrite) NSString *label, *symbol;
@property (nonatomic, readwrite, nullable) NSString *detail, *done, *confirmTitle, *confirmText, *confirmYes;
@property (nonatomic, readwrite, nullable) NSDictionary *fields;
@property (nonatomic, readwrite) BOOL destructive;
@end

@implementation SFIChoice
+ (instancetype)kind:(SFIChoiceKind)kind label:(NSString *)label symbol:(NSString *)symbol {
    SFIChoice *c = [SFIChoice new];
    c.kind = kind; c.label = label; c.symbol = symbol;
    return c;
}
+ (instancetype)mark:(NSDictionary *)fields label:(NSString *)label symbol:(NSString *)symbol done:(nullable NSString *)done {
    SFIChoice *c = [self kind:SFIChoiceMark label:label symbol:symbol];
    c.fields = fields; c.done = done;
    return c;
}
@end

@implementation SFIChoices

+ (NSString *)duration:(double)seconds {
    long s = lround(MAX(0, seconds)), h = s / 3600, m = (s % 3600) / 60;
    return h ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", h, m, s % 60] : [NSString stringWithFormat:@"%ld:%02ld", m, s % 60];
}

// the TV's download for its state (SFBrowseScreen+Context)
+ (NSArray *)downloadChoices:(SFIItem *)item {
    SFIDownload *dl = item.dl;
    NSString *st = dl.state ?: @"none";
    SFIChoice *(^mark)(NSDictionary *, NSString *, NSString *, NSString *_Nullable) = ^SFIChoice *(NSDictionary *f, NSString *l, NSString *sym, NSString *_Nullable done) {
        return [SFIChoice mark:f label:l symbol:sym done:done];
    };
    if ([st isEqualToString:@"queued"] || [st isEqualToString:@"running"]) {
        SFIChoice *c = mark(@{@"download": @NO}, @"Download abbrechen", @"xmark.circle", @"Download abgebrochen");
        c.detail = [st isEqualToString:@"queued"] ? @"wartet" : [NSString stringWithFormat:@"%.0f %%", dl.progress * 100];
        return @[c];
    }
    if ([st isEqualToString:@"failed"]) {
        SFIChoice *again = mark(@{@"download": @YES}, @"Erneut herunterladen", @"arrow.clockwise", nil);
        again.detail = dl.failure;
        return @[again, mark(@{@"download": @NO}, @"Aus Downloads entfernen", @"minus.circle", @"Aus Downloads entfernt")];
    }
    if ([st isEqualToString:@"done"]) {
        SFIChoice *keep = dl.kept ? mark(@{@"keep": @NO}, @"Behalten", @"pin.fill", @"Nicht mehr behalten")
                                  : mark(@{@"keep": @YES}, @"Behalten", @"pin", @"Wird behalten – nie zum Löschen vorgeschlagen");
        keep.detail = dl.kept ? @"An" : @"Aus";
        SFIChoice *del = mark(@{@"download": @NO}, @"Download löschen", @"trash", @"Download gelöscht");
        del.destructive = YES;
        if (dl.kept || dl.gone) {
            del.confirmTitle = @"Download löschen?";
            del.confirmText = dl.gone ? @"Dieses Video ist nicht mehr online – die Kopie auf dem Mac ist die einzige."
                                      : @"Dieses Video ist als „Behalten“ markiert.";
            del.confirmYes = @"Ja, endgültig löschen";
        }
        return @[keep, del];
    }
    return @[mark(@{@"download": @YES}, @"Herunterladen", @"arrow.down.circle", nil)];   // Sofa's answer says how it went
}

+ (NSArray *)choicesFor:(SFIItem *)item toPhone:(BOOL)toPhone channels:(BOOL)channels here:(NSString *)here {
    NSMutableArray *a = [NSMutableArray array];
    BOOL video = item.kind == SFIItemVideo, live = item.kind == SFIItemLive;
    if (video || live) {
        double p = item.watched ? 1 : item.progress;
        BOOL partly = p > 0 && p < 1;
        if (item.drm) {   // no misleading "Abspielen", only the honest explanation
            SFIChoice *c = [SFIChoice kind:SFIChoiceNote label:@"Kopiergeschützt (DRM)" symbol:@"lock"];
            c.detail = @"nicht abspielbar";
            [a addObject:c];
        } else {
            [a addObject:[SFIChoice kind:SFIChoicePlay label:partly ? @"Fortsetzen" : @"Abspielen" symbol:@"play.fill"]];
            if (partly) [a addObject:[SFIChoice kind:SFIChoicePlayFromStart label:@"Von Anfang abspielen" symbol:@"backward.end.fill"]];
            [a addObject:[SFIChoice kind:SFIChoiceToTV label:@"Auf dem Fernseher abspielen" symbol:@"tv"]];
        }
        if (video && !item.drm && item.itemID && p < 1)
            [a addObject:item.later ? [SFIChoice mark:@{@"later": @NO} label:@"Aus „Später ansehen“ entfernen" symbol:@"bookmark.slash" done:@"Aus „Später ansehen“ entfernt"]
                                    : [SFIChoice mark:@{@"later": @YES} label:@"Später ansehen" symbol:@"bookmark" done:@"Gemerkt – steht unter „Später ansehen“"]];
        if (video && !item.drm) {
            if (toPhone) [a addObject:[SFIChoice kind:SFIChoiceToPhone label:@"Aufs iPhone laden" symbol:@"iphone.and.arrow.forward"]];
            if (item.dl) [a addObjectsFromArray:[self downloadChoices:item]];
            [a addObject:p >= 1 ? [SFIChoice mark:@{@"watched": @NO} label:@"Als ungesehen markieren" symbol:@"eye.slash" done:nil]
                                : [SFIChoice mark:@{@"watched": @YES} label:@"Als gesehen markieren" symbol:@"eye" done:nil]];
            if (partly) [a addObject:[SFIChoice mark:@{@"forget": @YES} label:@"Aus „Weiterschauen“ entfernen" symbol:@"xmark.circle" done:nil]];
        }
        // to the episode's show or channel - not when that page is the one shown
        if (item.showRef && ![item.showRef isEqualToString:here ?: @""]) {
            NSString *to = channels ? @"Zum Kanal" : @"Zur Sendung";
            NSString *label = item.channel.length ? [NSString stringWithFormat:@"%@ „%@“", to, item.channel] : to;
            [a addObject:[SFIChoice kind:SFIChoiceOpenShow label:label symbol:@"rectangle.stack"]];
        }
    } else if (item.kind == SFIItemFolder) {
        [a addObject:[SFIChoice kind:SFIChoiceOpen label:@"Öffnen" symbol:@"chevron.right"]];
        if (item.followable) {
            NSString *t = item.title ?: @"";
            [a addObject:item.following
                ? [SFIChoice mark:@{@"follow": @NO} label:@"Nicht mehr folgen" symbol:@"star.slash" done:[NSString stringWithFormat:@"„%@“ entfernt", t]]
                : [SFIChoice mark:@{@"follow": @YES} label:@"Folgen" symbol:@"star"
                             done:[NSString stringWithFormat:@"Du folgst „%@“ – neue Folgen erscheinen unter „Neue Folgen“", t]]];
        }
    }
    return a;
}

@end
