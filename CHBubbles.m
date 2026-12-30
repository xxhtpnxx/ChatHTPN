#import "CHBubbles.h"
#import "CHStore.h"
#import "CHUtil.h"

#pragma mark - Hình tròn avatar

@interface CHHead : UIControl
@property (nonatomic, strong) CHChat *chat;
- (void)showChat:(CHChat *)chat badge:(NSInteger)badge;
@end

@implementation CHHead {
    UIImageView *_photo, *_icon;
    UILabel *_badge;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _photo = [UIImageView new];
        _photo.contentMode = UIViewContentModeScaleAspectFill;
        _photo.clipsToBounds = YES;
        _photo.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.9].CGColor;
        _photo.layer.borderWidth = 1.5;
        _icon = [UIImageView new];
        _icon.contentMode = UIViewContentModeScaleAspectFit;
        _badge = [UILabel new];
        _badge.backgroundColor = UIColor.systemRedColor;
        _badge.textColor = UIColor.whiteColor;
        _badge.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
        _badge.textAlignment = NSTextAlignmentCenter;
        _badge.clipsToBounds = YES;
        for (UIView *view in @[_photo, _icon, _badge]) [self addSubview:view];
        self.layer.shadowOpacity = 0.35;
        self.layer.shadowRadius = 5;
        self.layer.shadowOffset = CGSizeMake(0, 2);
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}

- (void)showChat:(CHChat *)chat badge:(NSInteger)badge {
    self.chat = chat;
    _photo.image = chat.avatar;
    _icon.image = CHAppIcon(chat.app);
    _badge.text = badge > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)badge];
    _badge.hidden = badge <= 0;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %ld tin chưa đọc", chat.title, (long)badge];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = self.bounds.size.width, inset = 5;
    _photo.frame = CGRectInset(self.bounds, inset, inset);
    _photo.layer.cornerRadius = _photo.bounds.size.width / 2;
    CGFloat icon = round(side * 0.34);
    _icon.frame = CGRectMake(side - icon - 1, side - icon - 1, icon, icon);
    CGFloat width = MAX(20, ceil([_badge sizeThatFits:self.bounds.size].width) + 9);
    _badge.frame = CGRectMake(side - width, 0, width, 20);
    _badge.layer.cornerRadius = 10;
    self.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:_photo.frame].CGPath;
}

@end

#pragma mark - Ô tin nhắn

@interface CHMessageCell : UITableViewCell
- (void)showMessage:(CHMessage *)message;
@end

@implementation CHMessageCell {
    UIView *_bubble;
    UILabel *_sender, *_text, *_time;
    NSLayoutConstraint *_left, *_right;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _bubble = [UIView new];
        _bubble.layer.cornerRadius = 16;
        _sender = [UILabel new];
        _sender.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _sender.textColor = UIColor.secondaryLabelColor;
        _text = [UILabel new];
        _text.font = [UIFont systemFontOfSize:16];
        _text.numberOfLines = 0;
        _time = [UILabel new];
        _time.font = [UIFont systemFontOfSize:10];
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_sender, _text, _time]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.spacing = 2;
        _bubble.translatesAutoresizingMaskIntoConstraints = NO;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_bubble];
        [_bubble addSubview:stack];
        UIView *box = self.contentView;
        _left = [_bubble.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:12];
        _right = [_bubble.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-12];
        [NSLayoutConstraint activateConstraints:@[
            [_bubble.topAnchor constraintEqualToAnchor:box.topAnchor constant:3],
            [_bubble.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-3],
            [_bubble.widthAnchor constraintLessThanOrEqualToAnchor:box.widthAnchor multiplier:0.78],
            [stack.leadingAnchor constraintEqualToAnchor:_bubble.leadingAnchor constant:12],
            [stack.trailingAnchor constraintEqualToAnchor:_bubble.trailingAnchor constant:-12],
            [stack.topAnchor constraintEqualToAnchor:_bubble.topAnchor constant:8],
            [stack.bottomAnchor constraintEqualToAnchor:_bubble.bottomAnchor constant:-7]
        ]];
    }
    return self;
}

- (void)showMessage:(CHMessage *)message {
    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"HH:mm";
    }
    _sender.text = message.sender;
    _sender.hidden = message.sender == nil;
    _text.text = message.text;
    _time.text = [formatter stringFromDate:message.date];
    _bubble.backgroundColor = message.mine ? UIColor.systemBlueColor : UIColor.secondarySystemFillColor;
    _text.textColor = message.mine ? UIColor.whiteColor : UIColor.labelColor;
    _time.textColor = message.mine ? [UIColor colorWithWhite:1 alpha:0.75] : UIColor.secondaryLabelColor;
    // Tắt cả hai trước để không có lúc nào bong bóng bị ép vào hai mép.
    _left.active = NO;
    _right.active = NO;
    (message.mine ? _right : _left).active = YES;
}

@end

#pragma mark - Điều khiển

@interface CHRootController : UIViewController
@property (nonatomic, copy) void (^onLayout)(void);
@end

@implementation CHRootController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.onLayout) self.onLayout();
}
@end

@interface CHBubbles () <UITableViewDataSource, UITextFieldDelegate, UIGestureRecognizerDelegate>
@end

@implementation CHBubbles {
    UIWindow *_window, *_trashWindow;
    UIView *_trash;
    CHHead *_head;
    CGPoint _center, _grab;
    BOOL _placed, _open, _overTrash, _sending;

    UIView *_dim, *_card;
    UIScrollView *_row;
    UILabel *_title, *_note;
    UIButton *_openButton, *_closeButton, *_send;
    UITableView *_table;
    UITextField *_field;
    CHChat *_current;
    CGFloat _keyboard;
}

+ (instancetype)shared {
    static CHBubbles *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [CHBubbles new]; });
    return shared;
}

#pragma mark Dựng cửa sổ

- (UIWindow *)makeWindowAtLevel:(UIWindowLevel)level {
    UIWindowScene *scene = nil;
    for (UIScene *item in UIApplication.sharedApplication.connectedScenes) {
        if (![item isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *candidate = (UIWindowScene *)item;
        if (candidate.screen != UIScreen.mainScreen) continue;
        if (!scene || candidate.activationState == UISceneActivationStateForegroundActive) scene = candidate;
    }
    if (!scene) return nil;
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.windowLevel = level;
    window.backgroundColor = UIColor.clearColor;
    return window;
}

- (BOOL)build {
    if (_window) return YES;
    _window = [self makeWindowAtLevel:UIWindowLevelStatusBar + 80];
    if (!_window) {
        CHLog(@"Chưa có scene để tạo cửa sổ");
        return NO;
    }
    CHRootController *root = [CHRootController new];
    _window.rootViewController = root;
    __weak CHBubbles *weakSelf = self;
    root.onLayout = ^{ [weakSelf layoutOpen]; };

    _head = [CHHead new];
    [_head addTarget:self action:@selector(expand) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)];
    [_head addGestureRecognizer:pan];
    [root.view addSubview:_head];
    [self buildCardIn:root.view];

    _trashWindow = [self makeWindowAtLevel:UIWindowLevelStatusBar + 79];
    _trashWindow.userInteractionEnabled = NO;
    UIViewController *trashRoot = [CHRootController new];
    _trashWindow.rootViewController = trashRoot;
    _trash = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
    _trash.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.8];
    _trash.layer.cornerRadius = 32;
    UIImageView *cross = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"xmark"]];
    cross.tintColor = UIColor.whiteColor;
    cross.contentMode = UIViewContentModeScaleAspectFit;
    cross.frame = CGRectMake(20, 20, 24, 24);
    [_trash addSubview:cross];
    [trashRoot.view addSubview:_trash];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(keyboardMoved:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [center addObserver:self selector:@selector(keyboardHidden:) name:UIKeyboardWillHideNotification object:nil];
    return YES;
}

- (void)buildCardIn:(UIView *)view {
    _dim = [UIView new];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    [_dim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(collapse)]];
    _row = [UIScrollView new];
    _row.showsHorizontalScrollIndicator = NO;
    _row.clipsToBounds = NO;

    _card = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial]];
    _card.layer.cornerRadius = 22;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.clipsToBounds = YES;
    UIView *box = ((UIVisualEffectView *)_card).contentView;

    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    _openButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_openButton setTitle:@"Mở app" forState:UIControlStateNormal];
    [_openButton addTarget:self action:@selector(openCurrent) forControlEvents:UIControlEventTouchUpInside];
    _closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_closeButton setImage:[UIImage systemImageNamed:@"trash"] forState:UIControlStateNormal];
    _closeButton.tintColor = UIColor.secondaryLabelColor;
    _closeButton.accessibilityLabel = @"Xoá bong bóng này";
    [_closeButton addTarget:self action:@selector(removeCurrent) forControlEvents:UIControlEventTouchUpInside];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.backgroundColor = UIColor.clearColor;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.dataSource = self;
    _table.rowHeight = UITableViewAutomaticDimension;
    _table.estimatedRowHeight = 56;
    _table.allowsSelection = NO;
    _table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [_table registerClass:CHMessageCell.class forCellReuseIdentifier:@"message"];

    _note = [UILabel new];
    _note.font = [UIFont systemFontOfSize:12];
    _note.textColor = UIColor.secondaryLabelColor;
    _note.textAlignment = NSTextAlignmentCenter;
    _note.numberOfLines = 2;
    _field = [UITextField new];
    _field.placeholder = @"Nhập tin nhắn";
    _field.backgroundColor = UIColor.tertiarySystemFillColor;
    _field.layer.cornerRadius = 19;
    _field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 1)];
    _field.leftViewMode = UITextFieldViewModeAlways;
    _field.returnKeyType = UIReturnKeySend;
    _field.delegate = self;
    _send = [UIButton buttonWithType:UIButtonTypeSystem];
    [_send setImage:[UIImage systemImageNamed:@"arrow.up.circle.fill"
                            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:28]] forState:UIControlStateNormal];
    _send.accessibilityLabel = @"Gửi";
    [_send addTarget:self action:@selector(sendReply) forControlEvents:UIControlEventTouchUpInside];

    for (UIView *item in @[_title, _openButton, _closeButton, _table, _note, _field, _send]) [box addSubview:item];
    for (UIView *item in @[_dim, _row, _card]) {
        item.hidden = YES;
        [view addSubview:item];
    }
}

#pragma mark Cập nhật

- (void)refresh {
    CHStore *store = CHStore.shared;
    BOOL show = CHPrefs.enabled && store.chats.count > 0 && !CHDeviceLocked();
    if (!show) {
        if (_open) [self collapse];
        _window.hidden = YES;
        _trashWindow.hidden = YES;
        return;
    }
    if (![self build]) return;
    if (_open) {
        if (![store.chats containsObject:_current]) _current = store.chats.firstObject;
        [self reloadCard];
    } else {
        [self layoutClosed];
    }
    [_head showChat:store.chats.firstObject badge:store.unread];
    _window.hidden = NO;
}

- (CGRect)screen { return UIScreen.mainScreen.bounds; }

// Lúc thu gọn, cửa sổ chỉ to bằng bong bóng nên phần còn lại của màn hình vẫn bấm được.
- (void)layoutClosed {
    CGFloat side = CHPrefs.bubbleSize + 10;
    CGRect screen = self.screen;
    if (!_placed) {
        _placed = YES;
        _center = CGPointMake(screen.size.width - side / 2 - 2, screen.size.height * 0.3);
    }
    _window.frame = CGRectMake(_center.x - side / 2, _center.y - side / 2, side, side);
    _head.frame = CGRectMake(0, 0, side, side);
}

#pragma mark Kéo thả

- (void)dragged:(UIPanGestureRecognizer *)pan {
    if (_open) return;
    CGPoint touch = [pan locationInView:_window];
    touch.x += _window.frame.origin.x;
    touch.y += _window.frame.origin.y;
    CGRect screen = self.screen;
    CGPoint target = CGPointMake(CGRectGetMidX(screen), screen.size.height - 110);

    if (pan.state == UIGestureRecognizerStateBegan) {
        _grab = CGPointMake(touch.x - _center.x, touch.y - _center.y);
        _overTrash = NO;
        _trashWindow.frame = screen;
        _trash.center = target;
        _trash.transform = CGAffineTransformIdentity;
        _trashWindow.hidden = NO;
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        _center = CGPointMake(touch.x - _grab.x, touch.y - _grab.y);
        BOOL over = hypot(_center.x - target.x, _center.y - target.y) < 75;
        if (over != _overTrash) {
            _overTrash = over;
            [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
            [UIView animateWithDuration:0.15 animations:^{
                self->_trash.transform = over ? CGAffineTransformMakeScale(1.35, 1.35) : CGAffineTransformIdentity;
                self->_trash.backgroundColor = over ? UIColor.systemRedColor : [UIColor colorWithWhite:0.1 alpha:0.8];
            }];
        }
        [self layoutClosed];
    } else if (pan.state >= UIGestureRecognizerStateEnded) {
        _trashWindow.hidden = YES;
        _trash.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.8];
        if (_overTrash && pan.state == UIGestureRecognizerStateEnded) {
            _overTrash = NO;
            _placed = NO;
            [CHStore.shared removeAll];
            return;
        }
        _overTrash = NO;
        CGFloat side = CHPrefs.bubbleSize + 10;
        CGPoint speed = [pan velocityInView:nil];
        BOOL right = _center.x + speed.x * 0.12 > CGRectGetMidX(screen);
        _center.x = right ? screen.size.width - side / 2 - 2 : side / 2 + 2;
        _center.y = MIN(MAX(_center.y + speed.y * 0.06, 60 + side / 2), screen.size.height - 50 - side / 2);
        [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0
                            options:UIViewAnimationOptionAllowUserInteraction animations:^{ [self layoutClosed]; } completion:nil];
    }
}

#pragma mark Mở và thu gọn

- (void)expand {
    if (_open || CHStore.shared.chats.count == 0) return;
    _open = YES;
    _keyboard = 0;
    _current = CHStore.shared.chats.firstObject;
    _head.hidden = YES;
    _dim.hidden = _row.hidden = _card.hidden = NO;
    _window.frame = self.screen;
    [_window makeKeyWindow];
    [self reloadCard];
    _card.alpha = _dim.alpha = _row.alpha = 0;
    _card.transform = CGAffineTransformMakeScale(0.92, 0.92);
    [UIView animateWithDuration:0.22 animations:^{
        self->_card.alpha = self->_dim.alpha = self->_row.alpha = 1;
        self->_card.transform = CGAffineTransformIdentity;
    }];
}

- (void)collapse {
    if (!_open) return;
    _open = NO;
    [_field resignFirstResponder];
    [_window resignKeyWindow];
    _dim.hidden = _row.hidden = _card.hidden = YES;
    _head.hidden = NO;
    _current = nil;
    _field.text = nil;
    [self layoutClosed];
    [self refresh];
}

- (void)reloadCard {
    if (!_open || !_current) return;
    if (_current.unread > 0) {
        [CHStore.shared markRead:_current];     // sẽ gọi lại refresh
        return;
    }
    for (UIView *view in _row.subviews.copy) if ([view isKindOfClass:CHHead.class]) [view removeFromSuperview];
    CGFloat side = CHPrefs.bubbleSize + 10, x = 0;
    for (CHChat *chat in CHStore.shared.chats) {
        CHHead *head = [[CHHead alloc] initWithFrame:CGRectMake(x, 0, side, side)];
        [head showChat:chat badge:chat.unread];
        head.alpha = chat == _current ? 1 : 0.6;
        [head addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
        [_row addSubview:head];
        x += side + 4;
    }
    _row.contentSize = CGSizeMake(x, side);

    _title.text = _current.title;
    BOOL reply = _current.canReply;
    _field.hidden = _send.hidden = !reply;
    if (!_sending) {
        _note.text = reply ? nil : [NSString stringWithFormat:@"%@ không cho trả lời từ thông báo này. Bấm “Mở app” để trả lời.", CHAppName(_current.app)];
    }
    [self layoutOpen];
    [_table reloadData];
    [self scrollToEnd];
}

- (void)scrollToEnd {
    NSInteger count = [_table numberOfRowsInSection:0];
    if (count == 0) return;
    [_table layoutIfNeeded];
    [_table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:count - 1 inSection:0]
                  atScrollPosition:UITableViewScrollPositionBottom animated:NO];
}

- (void)layoutOpen {
    if (!_open) return;
    CGRect screen = self.screen;
    CGFloat side = CHPrefs.bubbleSize + 10, top = 62;
    _dim.frame = screen;
    _row.frame = CGRectMake(12, top, screen.size.width - 24, side);
    CGFloat y = top + side + 10;
    CGFloat bottom = _keyboard > 0 ? _keyboard + 8 : 40;
    CGFloat height = MIN(screen.size.height - y - bottom, 520);
    CGRect frame = CGRectMake(10, y, screen.size.width - 20, MAX(height, 180));
    _card.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
    _card.center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));

    CGFloat width = frame.size.width, end = frame.size.height;
    _closeButton.frame = CGRectMake(width - 48, 4, 44, 44);
    _openButton.frame = CGRectMake(width - 128, 4, 80, 44);
    _title.frame = CGRectMake(16, 4, width - 150, 44);
    CGFloat input = _field.hidden ? 0 : 54;
    CGFloat note = _note.text.length ? 36 : 0;
    _field.frame = CGRectMake(12, end - 48, width - 68, 38);
    _send.frame = CGRectMake(width - 50, end - 51, 44, 44);
    _note.frame = CGRectMake(12, end - input - note - (input == 0 ? 6 : 0), width - 24, note);
    _table.frame = CGRectMake(0, 48, width, end - 48 - input - note - 6);
}

#pragma mark Nút bấm

- (void)picked:(CHHead *)head {
    if (head.chat == _current) {
        [self collapse];
        return;
    }
    _current = head.chat;
    _field.text = nil;
    [self reloadCard];
}

- (void)openCurrent {
    CHChat *chat = _current;
    [self collapse];
    if (chat) [CHStore.shared open:chat];
}

- (void)removeCurrent {
    CHChat *chat = _current;
    if (chat) [CHStore.shared removeChat:chat];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [self sendReply];
    return NO;
}

- (void)sendReply {
    NSString *text = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    CHChat *chat = _current;
    if (text.length == 0 || !chat || _sending) return;
    _sending = YES;
    _send.enabled = NO;
    _field.text = nil;
    _note.text = @"Đang gửi…";
    [self layoutOpen];
    [CHStore.shared reply:text to:chat completion:^(BOOL accepted) {
        self->_sending = NO;
        self->_send.enabled = YES;
        if (self->_open && self->_current == chat) {
            [self reloadCard];
            if (!accepted) {
                // Trả chữ lại ô nhập để không mất tin
                if (self->_field.text.length == 0) self->_field.text = text;
                self->_note.text = @"Chưa chắc đã gửi được. Bấm “Mở app” để kiểm tra trước khi gửi lại.";
                [self layoutOpen];
            }
        }
    }];
}

#pragma mark Bàn phím và bảng

- (void)keyboardMoved:(NSNotification *)note {
    if (!_open || !_field.isFirstResponder) return;
    CGRect frame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    _keyboard = MAX(0, self.screen.size.height - frame.origin.y);
    [self moveForKeyboard:note];
}

- (void)keyboardHidden:(NSNotification *)note {
    if (!_open || _keyboard == 0) return;
    _keyboard = 0;
    [self moveForKeyboard:note];
}

- (void)moveForKeyboard:(NSNotification *)note {
    [UIView animateWithDuration:[note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue] animations:^{ [self layoutOpen]; }];
    [self scrollToEnd];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _current.messages.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    CHMessageCell *cell = [tableView dequeueReusableCellWithIdentifier:@"message" forIndexPath:path];
    if (path.row < (NSInteger)_current.messages.count) [cell showMessage:_current.messages[path.row]];
    return cell;
}

@end
