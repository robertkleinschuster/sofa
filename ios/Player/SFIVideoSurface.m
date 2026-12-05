#import "SFIVideoSurface.h"
#import <AVKit/AVKit.h>
#import "SFIPlayback.h"

NSNotificationName const SFIPictureInPictureChanged = @"SFIPictureInPictureChanged";
NSNotificationName const SFIPlayerRestore = @"SFIPlayerRestore";

@interface SFIVideoSurface () <AVPictureInPictureControllerDelegate>
@end

@implementation SFIVideoSurface {
    NSPointerArray *_hosts;     // weak, in the order they claimed
    AVPictureInPictureController *_pip;
    BOOL _background;
    BOOL _backInApp;            // the app came to the front: Picture in Picture returns where the picture is
    BOOL _autoStarted;          // Picture in Picture began as the app left (not with its button)
    BOOL _pipStarting;          // between willStart and didStart/failedToStart: not active yet, but needs the player
}

+ (Class)layerClass { return AVPlayerLayer.class; }
- (AVPlayerLayer *)playerLayer { return (AVPlayerLayer *)self.layer; }

+ (instancetype)shared {
    static SFIVideoSurface *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[self alloc] initWithFrame:CGRectZero]; });
    return s;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _hosts = [NSPointerArray weakObjectsPointerArray];
        self.backgroundColor = UIColor.blackColor;
        self.userInteractionEnabled = NO;   // the controls above it take the touches
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.playerLayer.player = SFIPlayback.shared.player;
        self.playerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
        self.accessibilityElementsHidden = YES;
        if (AVPictureInPictureController.isPictureInPictureSupported) {
            _pip = [[AVPictureInPictureController alloc] initWithPlayerLayer:self.playerLayer];
            _pip.delegate = self;
            _pip.canStartPictureInPictureAutomaticallyFromInline = YES;
            [_pip addObserver:self forKeyPath:@"pictureInPicturePossible" options:0 context:NULL];
            [_pip addObserver:self forKeyPath:@"pictureInPictureActive" options:0 context:NULL];
        }
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
        [nc addObserver:self selector:@selector(foreground) name:UIApplicationWillEnterForegroundNotification object:nil];
        [nc addObserver:self selector:@selector(active) name:UIApplicationDidBecomeActiveNotification object:nil];
    }
    return self;
}

#pragma mark Hosts

- (void)claim:(UIView *)host {
    [self unclaimQuietly:host];
    [_hosts addPointer:(__bridge void *)host];
    [self place];
}

- (void)unclaim:(UIView *)host { [self unclaimQuietly:host]; [self place]; }

- (void)unclaimQuietly:(UIView *)host {
    for (NSUInteger i = _hosts.count; i > 0; i--) if ([_hosts pointerAtIndex:i - 1] == (__bridge void *)host) [_hosts removePointerAtIndex:i - 1];
    [_hosts compact];
}

- (void)place {
    UIView *to = nil;
    for (UIView *h in _hosts.allObjects.reverseObjectEnumerator) if (h.window) { to = h; break; }
    if (!to) to = _hosts.allObjects.lastObject;
    if (!to || self.superview == to) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [to insertSubview:self atIndex:0];
    self.frame = to.bounds;
    [CATransaction commit];
}

#pragma mark Background

// without Picture in Picture the sound plays on only when no video layer holds the player
- (void)background {
    _background = YES;
    [self letGoInBackground];
}

// in the background the layer keeps the player only for Picture in Picture - active or starting (it
// starts as the app leaves, and may not be active yet when the app is in the background)
- (void)letGoInBackground {
    if (_background && !_pip.isPictureInPictureActive && !_pipStarting) self.playerLayer.player = nil;
}

- (void)foreground {
    _background = NO;
    self.playerLayer.player = SFIPlayback.shared.player;
}

// back in the app (active: a stop asked before is not honoured): a picture that went into Picture in
// Picture as the app left returns to where it is shown - the player or the bar of the tab one is on.
// One started with its button stays.
- (void)active {
    if (_pip.isPictureInPictureActive && _autoStarted) { _backInApp = YES; [_pip stopPictureInPicture]; }
}

- (void)pictureInPictureControllerWillStartPictureInPicture:(AVPictureInPictureController *)pip {
    _pipStarting = YES;
    _autoStarted = UIApplication.sharedApplication.applicationState != UIApplicationStateActive;
}

- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)pip {
    _pipStarting = NO;
}

#pragma mark Picture in Picture

- (BOOL)pictureInPicturePossible { return _pip.isPictureInPicturePossible; }
- (BOOL)pictureInPictureActive { return _pip.isPictureInPictureActive; }

- (void)togglePictureInPicture {
    if (_pip.isPictureInPictureActive) [_pip stopPictureInPicture];
    else if (_pip.isPictureInPicturePossible) [_pip startPictureInPicture];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)ctx {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SFIPictureInPictureChanged object:self];
    });
}

- (void)pictureInPictureController:(AVPictureInPictureController *)pip restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))done {
    // its restore button: the player; the app coming to the front: the tab stays
    if (!_backInApp) [NSNotificationCenter.defaultCenter postNotificationName:SFIPlayerRestore object:self];
    done(YES);
}

// Picture in Picture closed while the app is in the background (its X): the sound must not keep the
// player held by the layer - as on entering the background
- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)pip {
    _backInApp = NO;
    _autoStarted = NO;
    _pipStarting = NO;
    [self letGoInBackground];
}

// it didn't start: in the background the sound plays on without the layer
- (void)pictureInPictureController:(AVPictureInPictureController *)pip failedToStartPictureInPictureWithError:(NSError *)error {
    NSLog(@"sofa: picture in picture: %@", error);
    _pipStarting = NO;
    _autoStarted = NO;
    [self letGoInBackground];
}

@end
