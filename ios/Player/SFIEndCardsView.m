#import "SFIEndCardsView.h"
#import "SFIPlayback.h"
#import "SFIImages.h"
#import "SFITheme.h"

static const NSTimeInterval kTick = 0.25;    // how often the time is looked at while there are cards
static const NSTimeInterval kFade = 0.3;

#pragma mark - One tile

@interface SFIEndCardTile : UIControl
@property (nonatomic, readonly) SFIEndCard *card;
@property (nonatomic) BOOL following;
@property (nonatomic) BOOL up;               // in its time window
@end

@implementation SFIEndCardTile {
    UIImageView *_picture;
    CAGradientLayer *_shade;
    UILabel *_title;
    UIView *_listPanel;
    UIImageView *_listMark;
    UILabel *_listLabel;
    UIButton *_pill;                         // follow: „Folgen“ / „Gefolgt“
    NSString *_loaded;
    CGSize _loadedSize, _pillFor;
}

- (instancetype)initWithCard:(SFIEndCard *)card {
    if ((self = [super initWithFrame:CGRectZero])) {
        _card = card;
        self.alpha = 0;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        _picture.clipsToBounds = YES;
        _picture.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
        _picture.userInteractionEnabled = NO;
        _picture.layer.borderColor = [UIColor colorWithWhite:1 alpha:card.round ? 0.9 : 0.22].CGColor;
        [self addSubview:_picture];
        if (!card.round) {
            _shade = [CAGradientLayer layer];
            _shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.78].CGColor];
            [_picture.layer addSublayer:_shade];
            _title = [UILabel new];
            _title.textColor = UIColor.whiteColor;
            _title.numberOfLines = 2;
            _title.text = card.title;
            [_picture addSubview:_title];
        }
        if (card.kind == SFIEndCardPlaylist) {   // YouTube's playlist mark: a panel on the right with the list sign
            _listPanel = [UIView new];
            _listPanel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72];
            _listMark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"list.and.film"]];
            _listMark.tintColor = UIColor.whiteColor;
            _listMark.contentMode = UIViewContentModeScaleAspectFit;
            _listLabel = [UILabel new];
            _listLabel.text = @"Playlist";
            _listLabel.textColor = UIColor.whiteColor;
            _listLabel.textAlignment = NSTextAlignmentCenter;
            for (UIView *v in @[_listMark, _listLabel]) [_listPanel addSubview:v];
            [_picture addSubview:_listPanel];
        }
        if (card.kind == SFIEndCardFollow) {
            UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
            c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
            c.contentInsets = NSDirectionalEdgeInsetsMake(3, 9, 3, 9);
            c.imagePadding = 4;
            _pill = [UIButton buttonWithConfiguration:c primaryAction:nil];
            _pill.userInteractionEnabled = NO;   // the whole tile is the button
            [self addSubview:_pill];
            self.following = card.item.following;
        }
        [self describe];
    }
    return self;
}

- (void)describe {
    NSString *t = _card.title ?: @"";
    switch (_card.kind) {
        case SFIEndCardVideo: self.accessibilityLabel = [NSString stringWithFormat:@"Video „%@“", t]; self.accessibilityHint = @"Spielt es ab."; break;
        case SFIEndCardPlaylist: self.accessibilityLabel = [NSString stringWithFormat:@"Playlist „%@“", t]; self.accessibilityHint = @"Öffnet die Playlist."; break;
        case SFIEndCardChannel: self.accessibilityLabel = [NSString stringWithFormat:@"Kanal „%@“", t]; self.accessibilityHint = @"Öffnet den Kanal."; break;
        case SFIEndCardFollow:
            self.accessibilityLabel = [NSString stringWithFormat:_following ? @"„%@“ gefolgt" : @"„%@“ folgen", t];
            self.accessibilityHint = _following ? @"Beendet das Folgen." : @"Neue Videos erscheinen unter „Neue Folgen“.";
            break;
    }
}

- (void)setFollowing:(BOOL)following {
    _following = following;
    if (!_pill) return;
    SFITheme *home = SFITheme.home;
    UIButtonConfiguration *c = _pill.configuration;
    CGFloat fs = MAX(10, MIN(14, round(self.bounds.size.width * 0.15)));   // to the circle's size
    c.attributedTitle = [[NSAttributedString alloc] initWithString:following ? @"Gefolgt" : @"Folgen"
                                                        attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:fs weight:UIFontWeightBold]}];
    c.image = [UIImage systemImageNamed:following ? @"checkmark" : @"plus"];
    c.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:fs - 2 weight:UIImageSymbolWeightBold];
    c.baseBackgroundColor = following ? [UIColor colorWithWhite:0.18 alpha:0.92] : home.accent;
    c.baseForegroundColor = following ? UIColor.whiteColor : home.accentText;
    _pill.configuration = c;
    [self describe];
    [self setNeedsLayout];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.95, 0.95) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat w = b.size.width;
    _picture.frame = b;
    _picture.layer.cornerRadius = _card.round ? w / 2 : MAX(4, round(w * 0.025));
    _picture.layer.borderWidth = _card.round ? MAX(1.5, round(w * 0.025)) : 1 / UIScreen.mainScreen.scale;
    CGFloat fs = MAX(10, MIN(16, round(w * 0.065)));
    if (_title) {
        _title.font = [UIFont systemFontOfSize:fs weight:UIFontWeightSemibold];
        CGFloat tw = w - (_listPanel ? round(w * 0.36) : 0) - 2 * round(fs * 0.6);
        CGFloat th = [_title sizeThatFits:CGSizeMake(tw, CGFLOAT_MAX)].height;
        th = MIN(th, ceil(_title.font.lineHeight * 2));
        _title.frame = CGRectMake(round(fs * 0.6), b.size.height - th - round(fs * 0.5), tw, th);
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        _shade.frame = CGRectMake(0, b.size.height * 0.35, w, b.size.height * 0.65);
        [CATransaction commit];
    }
    if (_listPanel) {
        CGFloat pw = round(w * 0.36);
        _listPanel.frame = CGRectMake(w - pw, 0, pw, b.size.height);
        CGFloat m = round(pw * 0.32);
        _listMark.frame = CGRectMake((pw - m) / 2, b.size.height / 2 - m * 0.75, m, m);
        _listLabel.font = [UIFont systemFontOfSize:MAX(9, fs - 2) weight:UIFontWeightMedium];
        _listLabel.frame = CGRectMake(2, CGRectGetMaxY(_listMark.frame) + 4, pw - 4, ceil(_listLabel.font.lineHeight));
    }
    if (_pill) {
        if (!CGSizeEqualToSize(b.size, _pillFor)) { _pillFor = b.size; self.following = _following; }   // its type follows the size
        CGSize s = [_pill sizeThatFits:CGSizeMake(w * 2, 30)];
        _pill.frame = CGRectMake(round((w - s.width) / 2), b.size.height - round(s.height * 0.55), s.width, s.height);
    }
    [self loadPicture];
}

// the picture at the size shown, once the tile is placed and up (nothing is fetched for a tile never seen)
- (void)loadPicture {
    CGSize size = self.bounds.size;
    if (!_up || size.width < 1 || !_card.img) return;
    if ([_loaded isEqualToString:_card.img] && CGSizeEqualToSize(size, _loadedSize)) return;
    _loaded = _card.img;
    _loadedSize = size;
    UIImage *now = [[SFIImages shared] cached:_card.img size:size fit:NO];
    if (now) { _picture.image = now; return; }
    __weak UIImageView *pic = _picture;
    [[SFIImages shared] load:_card.img size:size done:^(UIImage *image) {
        if (!image || !pic) return;
        [UIView transitionWithView:pic duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{ pic.image = image; } completion:nil];
    }];
}

- (void)setUp:(BOOL)up { _up = up; if (up) [self loadPicture]; }

// the pill hangs below a follow circle: it is part of the tile
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return [super pointInside:point withEvent:event] || (_pill && CGRectContainsPoint(CGRectInset(_pill.frame, -6, -6), point));
}

@end

#pragma mark - The end screen

@implementation SFIEndCardsView {
    NSArray *_cards;                 // the playback's (identity: a new stream brings new ones)
    NSArray *_tiles;
    NSTimer *_observer;              // the time, looked at while there are cards and the view is shown
    NSMutableDictionary *_following; // card index -> BOOL after a tap
    UISelectionFeedbackGenerator *_tick;
    CGSize _placedFor;               // the video's size the tiles were placed for (known only once it shows)
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _cards = @[]; _tiles = @[];
        _following = [NSMutableDictionary dictionary];
        _tick = [UISelectionFeedbackGenerator new];
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(refresh) name:SFIPlaybackChanged object:nil];
        [nc addObserver:self selector:@selector(refresh) name:SFIPlaybackSought object:nil];
    }
    return self;
}

- (void)dealloc { [self stopObserving]; }

- (void)didMoveToWindow { [super didMoveToWindow]; [self refresh]; }

- (void)refresh {
    NSArray *cards = SFIPlayback.shared.endCards;
    if (cards != _cards && ![cards isEqualToArray:_cards]) [self build:cards];
    SFIPlaybackState st = SFIPlayback.shared.state;   // the time moves only while it plays (a jump is told)
    if (self.window && _cards.count && (st == SFIPlaybackPlaying || st == SFIPlaybackBuffering)) [self startObserving]; else [self stopObserving];
    [self follow];
}

- (void)build:(NSArray *)cards {
    for (UIView *t in _tiles) [t removeFromSuperview];
    _cards = cards;
    [_following removeAllObjects];
    NSMutableArray *tiles = [NSMutableArray array];
    __weak SFIEndCardsView *me = self;
    for (SFIEndCard *c in cards) {
        SFIEndCardTile *t = [[SFIEndCardTile alloc] initWithCard:c];
        __weak SFIEndCardTile *wt = t;
        [t addAction:[UIAction actionWithHandler:^(UIAction *a) { [me open:wt]; }] forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:t];
        [tiles addObject:t];
    }
    _tiles = tiles;
    if (cards.count) NSLog(@"sofa: end cards: %lu from %.1f s", (unsigned long)cards.count, [[cards valueForKeyPath:@"@min.start"] doubleValue]);
    [self setNeedsLayout];
}

- (void)open:(SFIEndCardTile *)tile {
    if (!tile || !self.onOpen) return;
    [_tick selectionChanged];
    self.onOpen(tile.card);
}

- (void)setFollowing:(BOOL)following forCard:(SFIEndCard *)card {
    NSUInteger i = [_cards indexOfObjectIdenticalTo:card];
    if (i == NSNotFound) return;
    _following[@(i)] = @(following);
    [(SFIEndCardTile *)_tiles[i] setFollowing:following];
}

- (BOOL)followingOf:(SFIEndCard *)card {
    NSUInteger i = [_cards indexOfObjectIdenticalTo:card];
    NSNumber *n = i == NSNotFound ? nil : _following[@(i)];
    return n ? n.boolValue : card.item.following;
}

#pragma mark Time

- (void)startObserving {
    if (_observer) return;
    __weak SFIEndCardsView *me = self;
    _observer = [NSTimer scheduledTimerWithTimeInterval:kTick repeats:YES block:^(NSTimer *t) { [me follow]; }];
    _observer.tolerance = kTick / 4;
}

- (void)stopObserving {
    [_observer invalidate];
    _observer = nil;
}

// which tiles are up now: each in its window, while there is a picture (not loading, not failed)
- (void)follow {
    SFIPlayback *p = SFIPlayback.shared;
    SFIPlaybackState st = p.state;
    BOOL picture = st == SFIPlaybackPlaying || st == SFIPlaybackPaused || st == SFIPlaybackBuffering || st == SFIPlaybackEnded;
    double at = st == SFIPlaybackEnded && p.duration > 0 ? p.duration : p.position;
    if (_tiles.count && !CGSizeEqualToSize(p.player.currentItem.presentationSize, _placedFor)) [self setNeedsLayout];
    BOOL any = NO, changed = NO;
    for (SFIEndCardTile *t in _tiles) {
        BOOL up = picture && p.positionKnown && [t.card shownAt:at];
        if (up != t.up) { t.up = up; changed = YES; }
        any = any || up;
    }
    if (changed) [self apply:YES];
    if (any != _shown) {
        _shown = any;
        NSLog(@"sofa: end cards %@ at %.1f s", any ? @"shown" : @"hidden", at);
        if (self.onShownChanged) self.onShownChanged(any);
    }
}

- (void)setControlsShown:(BOOL)controlsShown {
    if (_controlsShown == controlsShown) return;
    _controlsShown = controlsShown;
    [self apply:YES];
}

- (void)apply:(BOOL)animated {
    void (^look)(void) = ^{
        for (SFIEndCardTile *t in self->_tiles) t.alpha = t.up && !self->_controlsShown ? 1 : 0;
    };
    if (animated && self.window) [UIView animateWithDuration:kFade delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:look completion:nil];
    else look();
    for (SFIEndCardTile *t in _tiles) t.accessibilityElementsHidden = !(t.up && !_controlsShown);
}

#pragma mark Layout, touches

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGSize vs = SFIPlayback.shared.player.currentItem.presentationSize;
    _placedFor = vs;
    SFIBox pic = SFIAspectFit(vs.width, vs.height, (SFIBox){b.origin.x, b.origin.y, b.size.width, b.size.height});
    for (SFIEndCardTile *t in _tiles) {
        SFIBox x = [t.card boxIn:pic];
        t.bounds = CGRectMake(0, 0, x.w, x.h);
        t.center = CGPointMake(x.x + x.w / 2, x.y + x.h / 2);
    }
}

// only the tiles that are up take touches; the rest goes to the controls below
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (_controlsShown) return nil;
    for (SFIEndCardTile *t in _tiles.reverseObjectEnumerator)
        if (t.up && [t pointInside:[self convertPoint:point toView:t] withEvent:event]) return t;
    return nil;
}

@end
