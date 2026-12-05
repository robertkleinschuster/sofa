#import "SFIConnectScreen.h"
#import "SFIConnection.h"
#import "SFITheme.h"

@interface SFIConnectScreen () <UITextFieldDelegate>
@end

@implementation SFIConnectScreen {
    UIScrollView *_scroll;
    UILabel *_title, *_hint, *_status;
    UITextField *_name;
    UIButton *_connect;
    UIActivityIndicatorView *_spinner;
    BOOL _busy;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SFITheme.home.background;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:_scroll];
    _title = [self label:nil font:[SFITheme.home type:SFITypeTitle] color:SFITheme.home.text];
    _hint = [self label:@"Gib den Namen des Macs ein, auf dem Sofa läuft. Dieses Gerät braucht Tailscale – mit demselben Konto wie der Mac."
                   font:[SFITheme.home type:SFITypeBody] color:SFITheme.home.textDim];
    _name = [UITextField new];
    _name.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Name des Macs (z. B. imac)" attributes:@{NSForegroundColorAttributeName: SFITheme.home.textDim}];
    _name.textColor = SFITheme.home.text;
    _name.font = [SFITheme.home type:SFITypeBody];
    _name.backgroundColor = SFITheme.home.surface;
    _name.layer.cornerRadius = 10;
    _name.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 1)];
    _name.leftViewMode = UITextFieldViewModeAlways;
    _name.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _name.autocorrectionType = UITextAutocorrectionTypeNo;
    _name.keyboardType = UIKeyboardTypeURL;
    _name.returnKeyType = UIReturnKeyGo;
    _name.delegate = self;
    // the Mac known before (a refusal), else the usual name
    _name.text = [SFIConnection.shared.host componentsSeparatedByString:@"."].firstObject ?: @"imac";
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.title = @"Verbinden";
    c.baseBackgroundColor = SFITheme.home.accent;
    c.baseForegroundColor = SFITheme.home.accentText;
    c.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    __weak SFIConnectScreen *me = self;
    _connect = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { [me connectTyped]; }]];
    _status = [self label:nil font:[SFITheme.home type:SFITypeBody] color:SFITheme.home.textDim];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = SFITheme.home.text;
    for (UIView *v in @[_title, _hint, _name, _connect, _status, _spinner]) [_scroll addSubview:v];
    [self showRefusal];
}

- (UILabel *)label:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
    UILabel *l = [UILabel new];
    l.text = text; l.font = font; l.textColor = color; l.numberOfLines = 0;
    return l;
}

// Sofa's no (if any): the title says so, the status why, the button asks again
- (void)showRefusal {
    NSString *refusal = SFIConnection.shared.refusal;
    _title.text = refusal ? @"Kein Zugang" : @"Mit Sofa verbinden";
    _status.text = refusal;
    _status.textColor = refusal ? SFITheme.home.text : SFITheme.home.textDim;
    UIButtonConfiguration *c = _connect.configuration;
    c.title = refusal ? @"Erneut versuchen" : @"Verbinden";
    _connect.configuration = c;
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat w = MIN(self.view.bounds.size.width - 2 * 24, 480), x = (self.view.bounds.size.width - w) / 2;
    __block CGFloat y = safe.top + 28;
    void (^place)(UIView *, CGFloat, CGFloat) = ^(UIView *v, CGFloat h, CGFloat after) {
        CGFloat hh = h > 0 ? h : [v sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
        v.frame = CGRectMake(x, y, w, hh);
        y += hh + after;
    };
    place(_title, 0, 10);
    place(_hint, 0, 24);
    place(_name, 48, 16);
    place(_connect, 50, 14);
    _spinner.center = CGPointMake(x + w / 2, y + 10);
    place(_status, 0, 24);
    _scroll.contentSize = CGSizeMake(self.view.bounds.size.width, y + safe.bottom);
}

- (void)connectTyped {
    if (_busy) return;
    [self.view endEditing:YES];
    [self say:@"Sofa wird gesucht …" busy:YES];
    [SFIConnection.shared discover:_name.text done:^(NSString *host, NSError *error) {
        if (!host) { [self say:[SFIAPI messageOf:error] busy:NO]; return; }
        self->_busy = NO;
        [self connectTo:host];
    }];
}

// while Sofa can't decide yet (not_ready) it says so calmly and asks again by itself (SFIConnection);
// the viewer may type another name meanwhile
- (void)connectTo:(NSString *)host {
    if (_busy) return;
    [self say:@"Verbinden …" busy:YES];
    [SFIConnection.shared connectTo:host waiting:^{
        [self say:@"Sofa prüft den Zugang …" busy:NO];
        [self->_spinner startAnimating];
    } done:^(NSError *error) {
        if (!error) return;   // allowed: the scene shows Sofa (SFIConnectionChanged)
        [self say:nil busy:NO];
        if (SFIConnection.shared.refusal) [self showRefusal]; else [self say:[SFIAPI messageOf:error] busy:NO];
    }];
}

- (void)say:(NSString *)text busy:(BOOL)busy {
    _busy = busy;
    _status.text = text;
    _status.textColor = SFITheme.home.textDim;
    _connect.enabled = !busy;
    if (busy) [_spinner startAnimating]; else [_spinner stopAnimating];
    [self.view setNeedsLayout];
}

- (BOOL)textFieldShouldReturn:(UITextField *)f {
    [self connectTyped];
    return YES;
}

@end
