#import "SFIPairScreen.h"
#import <AVFoundation/AVFoundation.h>
#import "SFIAccount.h"
#import "SFIStyle.h"

@interface SFIPairScreen () <AVCaptureMetadataOutputObjectsDelegate, UITextFieldDelegate>
@end

@implementation SFIPairScreen {
    UIScrollView *_scroll;
    UILabel *_title, *_hint, *_status;
    UIView *_camera;
    AVCaptureSession *_capture;
    AVCaptureVideoPreviewLayer *_preview;
    BOOL _noCamera;   // refused or missing: the typed way only
    UITextField *_name, *_code;
    UIButton *_connect;
    UIActivityIndicatorView *_spinner;
    BOOL _busy;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SFIStyle.background;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:_scroll];
    _title = [self label:@"Mit Sofa verbinden" font:SFIStyle.titleFont color:SFIStyle.text];
    _hint = [self label:@"Am Fernseher: Einstellungen → Sofa im Browser → „Gerät verbinden“. Halte die Kamera auf den QR-Code – oder gib den Namen des Macs und den Code ein."
                   font:SFIStyle.bodyFont color:SFIStyle.textDim];
    _camera = [UIView new];
    _camera.backgroundColor = SFIStyle.surface;
    _camera.layer.cornerRadius = 14;
    _camera.clipsToBounds = YES;
    _name = [self field:@"Name des Macs (z. B. imac)"];
    _name.text = @"imac";
    _name.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _name.autocorrectionType = UITextAutocorrectionTypeNo;
    _name.returnKeyType = UIReturnKeyNext;
    _code = [self field:@"Code vom Fernseher"];
    _code.keyboardType = UIKeyboardTypeNumberPad;
    _code.textContentType = UITextContentTypeOneTimeCode;
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.title = @"Verbinden";
    c.baseBackgroundColor = SFIStyle.accent;
    c.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    __weak SFIPairScreen *me = self;
    _connect = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { [me connectTyped]; }]];
    _status = [self label:nil font:SFIStyle.bodyFont color:SFIStyle.textDim];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = SFIStyle.text;
    for (UIView *v in @[_title, _hint, _camera, _name, _code, _connect, _status, _spinner]) [_scroll addSubview:v];
}

- (UILabel *)label:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
    UILabel *l = [UILabel new];
    l.text = text; l.font = font; l.textColor = color; l.numberOfLines = 0;
    return l;
}

- (UITextField *)field:(NSString *)placeholder {
    UITextField *f = [UITextField new];
    f.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholder attributes:@{NSForegroundColorAttributeName: SFIStyle.textDim}];
    f.textColor = SFIStyle.text;
    f.font = SFIStyle.bodyFont;
    f.backgroundColor = SFIStyle.surface;
    f.layer.cornerRadius = 10;
    f.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 1)];
    f.leftViewMode = UITextFieldViewModeAlways;
    f.delegate = self;
    return f;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat w = MIN(self.view.bounds.size.width - 2 * 24, 480), x = (self.view.bounds.size.width - w) / 2;
    __block CGFloat y = safe.top + 28;
    CGFloat (^place)(UIView *, CGFloat, CGFloat) = ^CGFloat(UIView *v, CGFloat h, CGFloat after) {
        CGFloat hh = h > 0 ? h : [v sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
        v.frame = CGRectMake(x, y, w, hh);
        y += hh + after;
        return y;
    };
    place(_title, 0, 10);
    place(_hint, 0, 20);
    place(_camera, w * 0.75, 20);
    _preview.frame = _camera.bounds;
    place(_name, 48, 10);
    place(_code, 48, 16);
    place(_connect, 50, 14);
    _spinner.center = CGPointMake(x + w / 2, y + 10);
    place(_status, 0, 24);
    _scroll.contentSize = CGSizeMake(self.view.bounds.size.width, y + safe.bottom);
}

// --- the QR code ---

// the camera (and the question for it) only when the person is to scan: not while a link pairs (the TV's
// QR code opened by the system camera, tools/test-ios)
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_busy) [self scan];
}

- (void)scan {
    if (_noCamera) return;
    if (!_capture) { [self startCamera]; return; }
    AVCaptureSession *s = _capture;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [s startRunning]; });
}

- (void)startCamera {
    AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (st == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self startCamera]; });
        }];
        return;
    }
    AVCaptureDevice *dev = st == AVAuthorizationStatusAuthorized ? [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo] : nil;
    AVCaptureDeviceInput *in = dev ? [AVCaptureDeviceInput deviceInputWithDevice:dev error:nil] : nil;
    if (!in) { [self cameraUnavailable]; return; }
    _capture = [AVCaptureSession new];
    AVCaptureMetadataOutput *out = [AVCaptureMetadataOutput new];
    if (![_capture canAddInput:in] || ![_capture canAddOutput:out]) { [self cameraUnavailable]; return; }
    [_capture addInput:in];
    [_capture addOutput:out];
    [out setMetadataObjectsDelegate:self queue:dispatch_get_main_queue()];
    out.metadataObjectTypes = @[AVMetadataObjectTypeQRCode];
    _preview = [AVCaptureVideoPreviewLayer layerWithSession:_capture];
    _preview.videoGravity = AVLayerVideoGravityResizeAspectFill;
    [_camera.layer addSublayer:_preview];
    AVCaptureSession *s = _capture;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [s startRunning]; });
    [self.view setNeedsLayout];
}

- (void)cameraUnavailable {
    if (_noCamera) return;
    _noCamera = YES;
    UILabel *l = [self label:@"Die Kamera ist nicht verfügbar – gib den Namen des Macs und den Code unten ein." font:SFIStyle.bodyFont color:SFIStyle.textDim];
    l.textAlignment = NSTextAlignmentCenter;
    l.frame = CGRectInset(_camera.bounds, 20, 20);
    l.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_camera addSubview:l];
}

- (void)captureOutput:(AVCaptureOutput *)output didOutputMetadataObjects:(NSArray *)objects fromConnection:(AVCaptureConnection *)connection {
    for (AVMetadataMachineReadableCodeObject *o in objects) {
        if (![o isKindOfClass:AVMetadataMachineReadableCodeObject.class]) continue;
        NSURL *url = o.stringValue ? [NSURL URLWithString:o.stringValue] : nil;
        SFIPairingLink *link = url ? [SFIPairingLink linkFromURL:url] : nil;
        if (link) { [self pairWith:link]; return; }
    }
}

// --- pairing ---

- (void)pairWith:(SFIPairingLink *)link {
    if (_busy) return;
    [self pairHost:link.host code:link.code];
}

- (void)connectTyped {
    if (_busy) return;
    NSString *code = [_code.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (code.length < 4) { [self say:@"Bitte den Code vom Fernseher eingeben." busy:NO]; return; }
    [self.view endEditing:YES];
    [self say:@"Sofa wird gesucht …" busy:YES];
    [SFIAccount.shared discover:_name.text done:^(NSString *host, NSError *error) {
        if (!host) { [self say:[SFIAPI messageOf:error] busy:NO]; return; }
        self->_busy = NO;
        [self pairHost:host code:code];
    }];
}

- (void)pairHost:(NSString *)host code:(NSString *)code {
    [self say:@"Verbinden …" busy:YES];
    [_capture stopRunning];
    [SFIAccount.shared pairWithHost:host code:code name:UIDevice.currentDevice.name done:^(NSError *error) {
        if (!error) return;   // paired: the scene shows Sofa (SFIAccountChanged)
        [self say:[SFIAPI messageOf:error] busy:NO];
        [self scan];
    }];
}

- (void)say:(NSString *)text busy:(BOOL)busy {
    _busy = busy;
    _status.text = text;
    _connect.enabled = !busy;
    if (busy) [_spinner startAnimating]; else [_spinner stopAnimating];
    [self.view setNeedsLayout];
}

- (BOOL)textFieldShouldReturn:(UITextField *)f {
    if (f == _name) [_code becomeFirstResponder]; else [self connectTyped];
    return YES;
}

- (void)dealloc { [_capture stopRunning]; }

@end
