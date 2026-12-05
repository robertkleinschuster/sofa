// SFIChoices - an item's options as Sofa's own options menu has them for the item's state
// (src/Browse/SFBrowseScreen+Context.m: the same labels, conditions, order and toasts), plus what only a
// phone has: "Auf dem Fernseher abspielen" and "Aufs iPhone laden". What the TV's menu offers for its
// own library (Platz schaffen, Alle Downloads löschen) the API doesn't reach yet (docs/ios.md).
// Pure (Foundation only): the UI shows them, the unit tests read them.
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SFIChoiceKind) {
    SFIChoiceNote,            // says something, does nothing (Kopiergeschützt)
    SFIChoicePlay,            // on this device, on from where it was (or the live channel)
    SFIChoicePlayFromStart,   // on this device, from the start
    SFIChoiceToTV,            // "Auf dem Fernseher abspielen"
    SFIChoiceMark,            // POST /mark with `fields`
    SFIChoiceToPhone,         // "Aufs iPhone laden" (SFIOffline)
    SFIChoiceOpenShow,        // the item's show
    SFIChoiceOpen,            // a folder's page
};

@interface SFIChoice : NSObject
@property (nonatomic, readonly) SFIChoiceKind kind;
@property (nonatomic, readonly) NSString *label;
@property (nonatomic, readonly, nullable) NSString *detail;    // the download's state ("42 %", the failure)
@property (nonatomic, readonly) NSString *symbol;              // an SF Symbol's name
@property (nonatomic, readonly, nullable) NSDictionary *fields;   // SFIChoiceMark
@property (nonatomic, readonly, nullable) NSString *done;      // what to tell after it worked (when Sofa says nothing)
@property (nonatomic, readonly) BOOL destructive;
// asked first: what can't be undone (a kept download, or the only copy of a video no longer online)
@property (nonatomic, readonly, nullable) NSString *confirmTitle, *confirmText, *confirmYes;
@end

@interface SFIChoices : NSObject
// `toPhone`: this device can take a copy of it now (none yet, or the last attempt failed); `channels`:
// the item's app has channels, not shows (SFIApp.channels); `here`: the show page shown now (no link to it)
+ (NSArray *)choicesFor:(SFIItem *)item toPhone:(BOOL)toPhone channels:(BOOL)channels here:(nullable NSString *)here;   // SFIChoice
+ (NSString *)duration:(double)seconds;                         // 1:02:03, 4:05
@end

NS_ASSUME_NONNULL_END
