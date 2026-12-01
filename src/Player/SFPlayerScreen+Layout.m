// SFPlayerScreen (Layout) - the player's layers placed for a size (picture, bar, titles, overlays),
// its titles, a message, the spinner. Split from SFPlayerScreen.m (lifecycle, progress, OSD) by
// responsibility.
#import "SFPlayerScreen.h"
#import "SFMediaProxy.h"
#import "SFSettings.h"
#import "SFLayers.h"
#import "SFStore.h"
#import "SFMPVEngine.h"
#import "SFApp.h"
#import "SFPower.h"
#import "SFPrebuffer.h"
#import "SFPlayerScreen+Private.h"
#import "SFPlayerBar.h"

@implementation SFPlayerScreen (Layout)

// overlays above the timeline (U(150) from the bottom) instead of on it
- (CGFloat)toastCenterFromBottom { return U(250); }

- (void)layoutForSize:(CGSize)size {
    CALayer *L = self.layer;
    SFTheme *t = self.theme;
    SFNoAnimate(^{
        L.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
        if (!self->_videoHost) {
            self->_videoHost = [CALayer layer];
            self->_videoHost.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
            [L insertSublayer:self->_videoHost atIndex:0];
        }
        self->_videoHost.frame = L.bounds;
        self->_engine.videoLayer.frame = self->_videoHost.bounds;

        [self->_osd removeFromSuperlayer];
        self->_osd = [CALayer layer];
        self->_osd.frame = L.bounds;
        self->_osd.opacity = 0;
        [L addSublayer:self->_osd];

        self->_topShade = [CAGradientLayer layer];
        self->_topShade.frame = CGRectMake(0, 0, size.width, U(300));
        self->_topShade.colors = @[(id)[NSColor colorWithDeviceWhite:0 alpha:0.8].CGColor, (id)[NSColor colorWithDeviceWhite:0 alpha:0].CGColor];
        [self->_osd addSublayer:self->_topShade];
        self->_bottomShade = [CAGradientLayer layer];
        self->_bottomShade.frame = CGRectMake(0, size.height - U(360), size.width, U(360));
        self->_bottomShade.colors = @[(id)[NSColor colorWithDeviceWhite:0 alpha:0].CGColor, (id)[NSColor colorWithDeviceWhite:0 alpha:0.85].CGColor];
        [self->_osd addSublayer:self->_bottomShade];

        CGFloat x = U(110), w = size.width - 2 * x;
        self->_channel = [SFLabel labelWithFont:[t medium:28] color:[NSColor colorWithDeviceWhite:1 alpha:0.75]];
        self->_channel.position = CGPointMake(x, U(70));
        [self->_osd addSublayer:self->_channel];
        // top right as in the lists: "[OK] halten: Info" (makes the gesture visible). The info panel
        // always has something (description, channel, audio/subtitles, up next), so always shown.
        self->_trackHint = [SFLabel labelWithFont:[t medium:26] color:[NSColor colorWithDeviceWhite:1 alpha:0.85]];
        self->_trackHint.text = @"halten: Info";
        self->_trackHint.alignment = NSRightTextAlignment;
        [self->_trackHint sizeToFitWidth:U(420)];
        self->_trackHint.position = CGPointMake(x + w - U(420), U(72));
        CGFloat hw = [self->_trackHint.text sizeWithAttributes:@{NSFontAttributeName: [t medium:26]}].width;
        self->_trackKey = [CALayer layer];
        self->_trackKey.borderColor = [NSColor colorWithDeviceWhite:1 alpha:0.85].CGColor;
        self->_trackKey.borderWidth = U(2); self->_trackKey.cornerRadius = U(8);
        self->_trackKey.frame = CGRectMake(x + w - hw - U(12) - U(52), U(70), U(52), U(34));
        SFLabel *ok = [SFLabel labelWithFont:[t bold:20] color:[NSColor colorWithDeviceWhite:1 alpha:0.85]];
        ok.text = @"OK"; ok.alignment = NSCenterTextAlignment;
        [ok sizeToFitWidth:U(52)];
        ok.position = CGPointMake(0, (U(34) - ok.bounds.size.height) / 2);
        [self->_trackKey addSublayer:ok];
        [self->_osd addSublayer:self->_trackKey];
        [self->_osd addSublayer:self->_trackHint];
        self->_title = [SFLabel labelWithFont:[t bold:50] color:[NSColor whiteColor]];
        self->_title.maxLines = 2;
        [self->_osd addSublayer:self->_title];

        CGFloat by = size.height - U(150);
        self->_barBg = [CALayer layer];
        self->_barBg.frame = CGRectMake(x, by, w, U(8));
        self->_barBg.cornerRadius = U(4);
        self->_barBg.backgroundColor = [NSColor colorWithDeviceWhite:1 alpha:0.25].CGColor;
        self->_barBg.masksToBounds = YES;
        self->_barBuffer = [CALayer layer];
        self->_barBuffer.anchorPoint = CGPointZero;
        self->_barBuffer.backgroundColor = [NSColor colorWithDeviceWhite:1 alpha:0.25].CGColor;
        [self->_barBg addSublayer:self->_barBuffer];
        [self setupStoredShade];
        self->_barFill = [CALayer layer];
        self->_barFill.anchorPoint = CGPointZero;
        NSColor *acc = t.seekBarColor;
        self->_barFill.backgroundColor = acc.CGColor;
        [self->_barBg addSublayer:self->_barFill];
        [self->_osd addSublayer:self->_barBg];
        self->_barKnob = [CALayer layer];
        self->_barKnob.bounds = CGRectMake(0, 0, U(22), U(22));
        self->_barKnob.cornerRadius = U(11);
        self->_barKnob.backgroundColor = acc.CGColor;
        self->_barKnob.shadowOpacity = 0.5; self->_barKnob.shadowRadius = U(4);
        SFShadowPathFromBounds(self->_barKnob);
        [self->_osd addSublayer:self->_barKnob];

        self->_elapsed = [SFLabel labelWithFont:[t medium:28] color:[NSColor whiteColor]];
        [self->_elapsed sizeToFitWidth:U(300)];
        self->_elapsed.position = CGPointMake(x, by + U(26));
        self->_remaining = [SFLabel labelWithFont:[t medium:28] color:[NSColor whiteColor]];
        self->_remaining.alignment = NSRightTextAlignment;
        [self->_remaining sizeToFitWidth:U(300)];
        self->_remaining.position = CGPointMake(x + w - U(300), by + U(26));
        self->_endsAt = [SFLabel labelWithFont:[t regular:26] color:[NSColor colorWithDeviceWhite:1 alpha:0.7]];
        self->_endsAt.alignment = NSCenterTextAlignment;
        [self->_endsAt sizeToFitWidth:U(500)];
        self->_endsAt.position = CGPointMake((size.width - U(500)) / 2, by + U(26));
        for (CALayer *l in @[self->_elapsed, self->_remaining, self->_endsAt]) [self->_osd addSublayer:l];

        // pause icon
        [self->_pauseIcon removeFromSuperlayer];
        [self->_message removeFromSuperlayer];
        self->_pauseIcon = [CALayer layer];
        self->_pauseIcon.bounds = CGRectMake(0, 0, U(140), U(140));
        self->_pauseIcon.cornerRadius = U(70);
        self->_pauseIcon.backgroundColor = [NSColor colorWithDeviceWhite:0 alpha:0.55].CGColor;
        self->_pauseIcon.position = CGPointMake(size.width / 2, size.height / 2);
        for (int i = 0; i < 2; i++) {
            CALayer *b = [CALayer layer];
            b.backgroundColor = CGColorGetConstantColor(kCGColorWhite);
            b.cornerRadius = U(4);
            b.frame = CGRectMake(U(46) + i * U(30), U(40), U(18), U(60));
            [self->_pauseIcon addSublayer:b];
        }
        self->_pauseIcon.opacity = 0;
        [L addSublayer:self->_pauseIcon];

        self->_message = [SFLabel labelWithFont:[t medium:34] color:[NSColor whiteColor]];
        self->_message.alignment = NSCenterTextAlignment;
        self->_message.maxLines = 4;
        [L addSublayer:self->_message];
    });
    [self esLayout];
    [self updateTitles];
}

- (void)updateTitles {
    CGFloat w = self.size.width - U(220);
    SFNoAnimate(^{
        self->_channel.text = self->_item.channel ?: @"";
        [self->_channel sizeToFitWidth:w];
        self->_title.text = self->_item.title ?: @"";
        [self->_title sizeToFitWidth:w];
        self->_title.position = CGPointMake(U(110), U(70) + (self->_channel.text.length ? U(42) : 0));
    });
}

- (void)showMessage:(NSString *)msg {
    SFNoAnimate(^{
        self->_message.text = msg;
        CGFloat h = [self->_message sizeToFitWidth:U(1300)];
        self->_message.position = CGPointMake((self.size.width - U(1300)) / 2, (self.size.height - h) / 2);
    });
}

// The spinner's rule: until this open's first frame is up, and while running playback waits for data
- (BOOL)awaitingPicture {
    if (_failed) return NO;
    return !_engine.started || (_engine.playing && !_engine.likelyToKeepUp);
}

- (void)showSpinner:(BOOL)on {
    if (on != (_spinner != nil)) SFLog(@"player: spinner %@", on ? @"on" : @"off");
    if (on && !_spinner) {
        _spinner = [CALayer layer];
        CAShapeLayer *arc = [CAShapeLayer layer];
        CGFloat r = U(40);
        arc.frame = CGRectMake(0, 0, 2 * r, 2 * r);
        CGPathRef ep = CGPathCreateWithEllipseInRect(CGRectInset(arc.bounds, U(4), U(4)), NULL);
        arc.path = ep;
        CGPathRelease(ep);
        arc.fillColor = nil;
        arc.strokeColor = CGColorGetConstantColor(kCGColorWhite);
        arc.lineWidth = U(6); arc.lineCap = kCALineCapRound; arc.strokeEnd = 0.7;
        _spinner.bounds = arc.frame;
        [_spinner addSublayer:arc];
        _spinner.position = CGPointMake(self.size.width / 2, self.size.height / 2);
        CABasicAnimation *rot = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        rot.fromValue = @0; rot.toValue = @(2 * M_PI); rot.duration = 0.9; rot.repeatCount = HUGE_VALF;
        [_spinner addAnimation:rot forKey:@"spin"];
        SFNoAnimate(^{ [self.layer addSublayer:self->_spinner]; });
    } else if (!on && _spinner) {
        [_spinner removeFromSuperlayer]; _spinner = nil;
    }
}

@end
