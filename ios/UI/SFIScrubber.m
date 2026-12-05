#import "SFIScrubber.h"
#import "SFITheme.h"
#import "SFITimeline.h"

static const CGFloat kTrack = 4, kTrackActive = 10;     // the bar's thickness, at rest and while dragging
static const CGFloat kThumb = 12, kThumbActive = 0;     // the knob (gone while dragging: the thick bar is the handle)
static const CGFloat kBarRow = 28, kTextRow = 18;
static const double kStep = 10;                         // VoiceOver's adjustment

@implementation SFIScrubber {
    CALayer *_track, *_fill, *_thumb;
    UILabel *_elapsed, *_remaining, *_livePill;
    double _base, _duration;          // the position at _baseAt (systemUptime)
    NSTimeInterval _baseAt;
    BOOL _running;
    double _dragPosition;
    NSTimer *_texts;
    UIImpactFeedbackGenerator *_haptic;
    BOOL _animatingGrow;              // the thickness changes animated (a drag begins or ends)
}

+ (CGFloat)height { return kBarRow + kTextRow; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _track = [CALayer layer];
        _track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        _fill = [CALayer layer];
        self.fillColor = SFITheme.home.seekBar;
        _fill.anchorPoint = CGPointMake(0, 0.5);
        _thumb = [CALayer layer];
        _thumb.backgroundColor = UIColor.whiteColor.CGColor;
        _thumb.shadowOpacity = 0.3; _thumb.shadowRadius = 2; _thumb.shadowOffset = CGSizeMake(0, 1);
        _track.masksToBounds = YES;
        [_track addSublayer:_fill];
        [self.layer addSublayer:_track];
        [self.layer addSublayer:_thumb];
        _elapsed = [self timeLabel:NSTextAlignmentLeft];
        _remaining = [self timeLabel:NSTextAlignmentRight];
        _livePill = [UILabel new];
        _livePill.text = @"LIVE";
        _livePill.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
        _livePill.textColor = UIColor.whiteColor;
        _livePill.textAlignment = NSTextAlignmentCenter;
        _livePill.backgroundColor = [UIColor colorWithRed:0xe5 / 255.0 green:0x16 / 255.0 blue:0x2a / 255.0 alpha:1];   // the TV's LIVE
        _livePill.layer.cornerRadius = 4;
        _livePill.clipsToBounds = YES;
        _livePill.hidden = YES;
        [self addSubview:_livePill];
        _haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitAdjustable;
        self.accessibilityLabel = @"Wiedergabeposition";
    }
    return self;
}

- (void)setFillColor:(UIColor *)fillColor {
    if ([fillColor isEqual:_fillColor]) return;
    _fillColor = fillColor;
    [CATransaction begin]; [CATransaction setDisableActions:YES];   // a colour change never touches the running bar's animation
    _fill.backgroundColor = fillColor.CGColor;
    [CATransaction commit];
}

- (UILabel *)timeLabel:(NSTextAlignment)alignment {
    UILabel *l = [UILabel new];
    l.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    l.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    l.textAlignment = alignment;
    [self addSubview:l];
    return l;
}

#pragma mark Position

- (double)now { return NSProcessInfo.processInfo.systemUptime; }

- (double)position {
    if (_scrubbing) return _dragPosition;
    double p = _base + (_running ? MAX(0, self.now - _baseAt) : 0);
    return _duration > 0 ? MIN(p, _duration) : p;
}

- (void)setPosition:(double)position duration:(double)duration running:(BOOL)running {
    _base = MAX(0, isfinite(position) ? position : 0);
    _duration = isfinite(duration) && duration > 0 ? duration : 0;
    _baseAt = self.now;
    _running = running && _duration > 0;
    if (_scrubbing) return;   // the finger rules; the new position shows on release
    [self showBar];
    [self showTexts];
    [self clockTexts];
}

- (void)setLive:(BOOL)live {
    if (_live == live) return;
    _live = live;
    [self setNeedsLayout];
    [self showTexts];
}

- (void)setCompact:(BOOL)compact { _compact = compact; [self setNeedsLayout]; }

// the bar at the position now and, while running, its animation to the end at real time
- (void)showBar {
    CGFloat w = _track.bounds.size.width;
    double p = self.position, d = _duration;
    CGFloat x = d > 0 ? (CGFloat)(MIN(1, p / d) * w) : 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_fill removeAllAnimations];
    [_thumb removeAllAnimations];
    _fill.bounds = CGRectMake(0, 0, x, _track.bounds.size.height);
    _fill.position = CGPointMake(0, _track.bounds.size.height / 2);
    _thumb.position = CGPointMake(_track.frame.origin.x + x, CGRectGetMidY(_track.frame));
    [CATransaction commit];
    if (!_running || d <= 0 || p >= d || w <= 0 || !self.window) return;
    CFTimeInterval left = d - p;
    CABasicAnimation *grow = [CABasicAnimation animationWithKeyPath:@"bounds.size.width"];
    grow.fromValue = @(x); grow.toValue = @(w); grow.duration = left;
    grow.removedOnCompletion = YES;
    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"position.x"];
    move.fromValue = @(_track.frame.origin.x + x); move.toValue = @(_track.frame.origin.x + w); move.duration = left;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fill.bounds = CGRectMake(0, 0, w, _track.bounds.size.height);   // the model at the end, the animation runs to it
    _thumb.position = CGPointMake(_track.frame.origin.x + w, CGRectGetMidY(_track.frame));
    [_fill addAnimation:grow forKey:@"run"];
    [_thumb addAnimation:move forKey:@"run"];
    [CATransaction commit];
}

- (void)showTexts {
    _livePill.hidden = !_live;
    _elapsed.hidden = _remaining.hidden = _live || _compact;
    _track.hidden = _thumb.hidden = _live;
    double p = self.position;
    _elapsed.text = SFIClockText(p);
    _remaining.text = _duration > 0 ? SFIRemainingText(p, _duration) : @"";
    self.accessibilityValue = _live ? @"Live" : _duration > 0 ? [NSString stringWithFormat:@"%@ von %@", SFIClockText(p), SFIClockText(_duration)] : SFIClockText(p);
}

// the texts change on the second: a timer only while running and on screen
- (void)clockTexts {
    [_texts invalidate];
    _texts = nil;
    if (!_running || !self.window || _scrubbing) return;
    double p = self.position;
    double next = floor(p) + 1 - p;
    __weak SFIScrubber *me = self;
    _texts = [NSTimer scheduledTimerWithTimeInterval:MAX(0.05, next) repeats:NO block:^(NSTimer *t) {
        SFIScrubber *s = me;
        [s showTexts];
        [s clockTexts];
    }];
    _texts.tolerance = 0.02;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self showBar];      // animations don't survive leaving the window
    [self showTexts];
    [self clockTexts];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat t = _scrubbing ? kTrackActive : kTrack;
    CGFloat barY = _compact ? self.bounds.size.height / 2 : kBarRow / 2;
    [CATransaction begin];
    [CATransaction setDisableActions:!_animatingGrow];
    _track.frame = CGRectMake(0, barY - t / 2, w, t);
    _track.cornerRadius = t / 2;
    CGFloat k = _scrubbing ? kThumbActive : kThumb;
    _thumb.bounds = CGRectMake(0, 0, k, k);
    _thumb.cornerRadius = k / 2;
    [CATransaction commit];
    _elapsed.frame = CGRectMake(0, kBarRow, w / 2, kTextRow - 2);
    _remaining.frame = CGRectMake(w / 2, kBarRow, w / 2, kTextRow - 2);
    _livePill.frame = CGRectMake(0, (kBarRow - 18) / 2 + 2, 40, 18);
    if (!_scrubbing) [self showBar];
    else [self showDrag];
}

#pragma mark Dragging

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return !_live && CGRectContainsPoint(CGRectInset(self.bounds, -8, -10), point);   // a finger-sized target
}

- (double)positionAt:(CGPoint)point {
    CGFloat w = _track.bounds.size.width;
    return w > 0 && _duration > 0 ? MAX(0, MIN(1, point.x / w)) * _duration : 0;
}

- (void)grow:(BOOL)on {
    _scrubbing = on;
    _animatingGrow = YES;
    [CATransaction begin];
    [CATransaction setAnimationDuration:0.18];
    [self layoutSubviews];
    [CATransaction commit];
    _animatingGrow = NO;
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (_live || _duration <= 0) return NO;
    [_haptic impactOccurred];
    _dragPosition = [self positionAt:[touch locationInView:self]];
    [_texts invalidate];
    _texts = nil;
    [self grow:YES];
    [self showDrag];
    if (self.onScrub) self.onScrub(_dragPosition);
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _dragPosition = [self positionAt:[touch locationInView:self]];
    [self showDrag];
    if (self.onScrub) self.onScrub(_dragPosition);
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (touch) _dragPosition = [self positionAt:[touch locationInView:self]];
    [self release:YES];
}

- (void)cancelTrackingWithEvent:(UIEvent *)event { [self release:NO]; }

// the drag ends: seek there (or, cancelled, back to where it was)
- (void)release:(BOOL)seek {
    double to = _dragPosition;
    [self grow:NO];
    if (seek) {
        _base = to; _baseAt = self.now;   // shown at the target until the caller says otherwise
        [_haptic impactOccurred];
        if (self.onSeek) self.onSeek(to);
    }
    [self showBar];
    [self showTexts];
    [self clockTexts];
}

- (void)showDrag {
    CGFloat w = _track.bounds.size.width;
    CGFloat x = _duration > 0 ? (CGFloat)(_dragPosition / _duration * w) : 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_fill removeAllAnimations];
    [_thumb removeAllAnimations];
    _fill.bounds = CGRectMake(0, 0, x, _track.bounds.size.height);
    _fill.position = CGPointMake(0, _track.bounds.size.height / 2);
    _thumb.position = CGPointMake(_track.frame.origin.x + x, CGRectGetMidY(_track.frame));
    [CATransaction commit];
    [self showTexts];
}

#pragma mark VoiceOver

- (void)accessibilityIncrement { [self step:kStep]; }
- (void)accessibilityDecrement { [self step:-kStep]; }
- (void)step:(double)delta {
    if (_live || _duration <= 0) return;
    double to = SFISeekTarget(self.position, delta, _duration);
    [self setPosition:to duration:_duration running:_running];
    if (self.onSeek) self.onSeek(to);
}

@end
