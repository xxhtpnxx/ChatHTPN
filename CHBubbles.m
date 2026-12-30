#import "CHBubbles.h"
#import "CHStore.h"
#import "CHUtil.h"
#import "CHFaceFile.h"
#import <notify.h>
#import <objc/message.h>

#pragma mark - Màu

typedef struct { uint32_t card, header, headerText, headerSub, text, sub, incoming, mine, mineText, line, field, accent; BOOL dark; } CHTheme;

static NSString *sThemeApp;      // app của chat đang mở, cho kiểu "Như app"

static CHTheme CHCurrentTheme(void) {
    static const CHTheme themes[] = {
        {0x1C1C20, 0x26262B, 0xF4F4F6, 0xA2A2AB, 0xF4F4F6, 0xA2A2AB, 0x34343B, 0x2F7DF6, 0xFFFFFF, 0x38383F, 0x2A2A30, 0x2F7DF6, YES},
        {0xFFFFFF, 0x0B6EF0, 0xFFFFFF, 0xE2EEFF, 0x14171C, 0x5C6570, 0xEEF1F5, 0xD8EBFF, 0x0C2F57, 0xE1E5EA, 0xEEF1F5, 0x2F7DF6, NO},
        {0x0D0D10, 0x0D0D10, 0xF6F5FA, 0xA29FB0, 0xF6F5FA, 0xA29FB0, 0x26242E, 0x7A4DF3, 0xFFFFFF, 0x26242E, 0x26242E, 0x7A4DF3, YES},
    };
    static const CHTheme zalo = {0xE2E9F1, 0x0A84FF, 0xFFFFFF, 0xDCEEFF, 0x111418, 0x5C6570, 0xFFFFFF, 0xCFF0FF, 0x111418, 0xCBD5E0, 0xFFFFFF, 0x0A7CFF, NO};
    static const CHTheme messenger = {0xFFFFFF, 0xFFFFFF, 0x050505, 0x65676B, 0x050505, 0x65676B, 0xF0F2F5, 0x2E6BF6, 0xFFFFFF, 0xE4E6EB, 0xF0F2F5, 0x2E6BF6, NO};
    if (CHPrefs.theme == 3) return [sThemeApp isEqualToString:@"vn.com.vng.zingalo"] ? zalo : messenger;
    return themes[CHPrefs.theme];
}

static UIColor *CHColor(uint32_t rgb) {
    return [UIColor colorWithRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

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

#pragma mark - Avatar kèm tên trong khay

@interface CHTile : UIControl
@property (nonatomic, readonly) CHChat *chat;
- (instancetype)initWithChat:(CHChat *)chat selected:(BOOL)selected;
@end

@implementation CHTile
- (instancetype)initWithChat:(CHChat *)chat selected:(BOOL)selected {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 72, 84)])) {
        _chat = chat;
        CHTheme theme = CHCurrentTheme();
        UIView *ring = [[UIView alloc] initWithFrame:CGRectMake(5, 0, 62, 62)];
        ring.layer.cornerRadius = 31;
        ring.layer.borderWidth = selected ? 3 : 0;
        ring.layer.borderColor = CHColor(theme.accent).CGColor;
        CHHead *head = [[CHHead alloc] initWithFrame:CGRectMake(5, 0, 62, 62)];
        [head showChat:chat badge:chat.unread];
        UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(2, 65, 68, 16)];
        name.text = chat.title;
        name.textAlignment = NSTextAlignmentCenter;
        name.font = [UIFont systemFontOfSize:11.5 weight:selected ? UIFontWeightSemibold : UIFontWeightRegular];
        name.textColor = CHColor(selected ? theme.text : theme.sub);
        for (UIView *view in @[ring, head, name]) {
            view.userInteractionEnabled = NO;
            [self addSubview:view];
        }
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = head.accessibilityLabel;
        self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    }
    return self;
}
@end

#pragma mark - Ô tin nhắn

@interface CHMessageCell : UITableViewCell
- (void)showMessage:(CHMessage *)message after:(CHMessage *)previous in:(CHChat *)chat;
@end

@implementation CHMessageCell {
    UIView *_bubble;
    UILabel *_sender, *_text, *_time;
    UIImageView *_face, *_picture;
    NSLayoutConstraint *_left, *_right, *_timeHeight, *_gap, *_pictureWidth, *_pictureHeight;
    NSArray<NSLayoutConstraint *> *_padding;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _time = [UILabel new];
        _time.font = [UIFont systemFontOfSize:11];
        _time.textAlignment = NSTextAlignmentCenter;
        _bubble = [UIView new];
        _bubble.layer.cornerRadius = 18;
        _bubble.layer.cornerCurve = kCACornerCurveContinuous;
        _sender = [UILabel new];
        _sender.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _text = [UILabel new];
        _text.font = [UIFont systemFontOfSize:16];
        _text.numberOfLines = 0;
        _face = [UIImageView new];
        _face.contentMode = UIViewContentModeScaleAspectFill;
        _face.clipsToBounds = YES;
        _face.layer.cornerRadius = 15;
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFit;
        _picture.clipsToBounds = YES;
        _picture.layer.cornerRadius = 14;
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_sender, _picture, _text]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.spacing = 2;
        stack.alignment = UIStackViewAlignmentLeading;
        for (UIView *view in @[_time, _bubble, stack, _face]) view.translatesAutoresizingMaskIntoConstraints = NO;
        UIView *box = self.contentView;
        [box addSubview:_time];
        [box addSubview:_bubble];
        [box addSubview:_face];
        [_bubble addSubview:stack];
        _left = [_bubble.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:48];
        _right = [_bubble.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-12];
        _timeHeight = [_time.heightAnchor constraintEqualToConstant:0];
        _gap = [_bubble.topAnchor constraintEqualToAnchor:_time.bottomAnchor constant:2];
        NSLayoutConstraint *bottom = [_bubble.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-2];
        bottom.priority = 999;
        _pictureWidth = [_picture.widthAnchor constraintEqualToConstant:1];
        _pictureHeight = [_picture.heightAnchor constraintEqualToConstant:1];
        _pictureHeight.priority = 998;
        _padding = @[
            [stack.leadingAnchor constraintEqualToAnchor:_bubble.leadingAnchor constant:13],
            [_bubble.trailingAnchor constraintEqualToAnchor:stack.trailingAnchor constant:13],
            [stack.topAnchor constraintEqualToAnchor:_bubble.topAnchor constant:9],
            [_bubble.bottomAnchor constraintEqualToAnchor:stack.bottomAnchor constant:9]];
        [NSLayoutConstraint activateConstraints:_padding];
        [NSLayoutConstraint activateConstraints:@[
            [_face.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:10],
            [_face.topAnchor constraintEqualToAnchor:_bubble.topAnchor],
            [_face.widthAnchor constraintEqualToConstant:30],
            [_face.heightAnchor constraintEqualToConstant:30],
            _pictureWidth, _pictureHeight,
            [_time.topAnchor constraintEqualToAnchor:box.topAnchor],
            [_time.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],
            [_time.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],
            _timeHeight, _gap, bottom,
            [_bubble.widthAnchor constraintLessThanOrEqualToAnchor:box.widthAnchor multiplier:0.76]
        ]];
    }
    return self;
}

- (void)showMessage:(CHMessage *)message after:(CHMessage *)previous in:(CHChat *)chat {
    static NSDateFormatter *today, *older;
    if (!today) {
        today = [NSDateFormatter new];
        today.dateFormat = @"'Hôm nay' HH:mm";
        older = [NSDateFormatter new];
        older.dateFormat = @"dd/MM HH:mm";
    }
    CHTheme theme = CHCurrentTheme();
    // Chỉ hiện giờ ở tin đầu, hoặc khi cách tin trước từ 5 phút.
    BOOL showTime = message.date && (!previous.date || [message.date timeIntervalSinceDate:previous.date] >= 300);
    NSDateFormatter *formatter = message.date && [NSCalendar.currentCalendar isDateInToday:message.date] ? today : older;
    _time.text = showTime ? [formatter stringFromDate:message.date] : nil;
    _time.textColor = CHColor(theme.sub);
    _timeHeight.constant = showTime ? 28 : 0;
    _gap.constant = !showTime && previous.mine != message.mine ? 9 : 2;

    BOOL sameSender = !showTime && !previous.mine && [previous.sender isEqualToString:message.sender ?: @""];
    _sender.text = message.sender;
    _sender.hidden = message.sender == nil || sameSender;
    _sender.textColor = CHColor(theme.sub);
    _text.text = message.text;
    UIImage *picture = message.image ?: (message.imagePath ? [UIImage imageWithContentsOfFile:message.imagePath] : nil);
    _picture.image = picture;
    _picture.hidden = picture == nil;
    if (picture) {
        // Ảnh chụp màn hình ở tỉ lệ 2x nên chia đôi là về đúng cỡ trong app.
        CGFloat width = message.image ? 220 : picture.size.width * picture.scale / 2, height = width * picture.size.height / MAX(picture.size.width, 1);
        CGFloat fit = MIN(1, MIN(250 / width, 340 / height));
        _pictureWidth.constant = floor(width * fit);
        _pictureHeight.constant = floor(height * fit);
    } else {
        _pictureWidth.constant = _pictureHeight.constant = 1;
    }
    _text.hidden = picture && (message.imagePath || [message.text hasPrefix:@"["]);
    BOOL bare = picture && _text.hidden;
    for (NSLayoutConstraint *item in _padding) item.constant = bare ? 0 : (item.firstAttribute == NSLayoutAttributeLeading || item.firstAttribute == NSLayoutAttributeTrailing ? 13 : 9);
    BOOL firstOfRun = !message.mine && (showTime || !previous || previous.mine || !(sameSender || (!message.sender && !previous.sender)));
    _face.hidden = !firstOfRun;
    _face.image = firstOfRun ? (chat.group && message.sender ? [CHStore faceOf:message.sender app:chat.app] : chat.avatar) : nil;
    _text.textColor = CHColor(message.mine ? theme.mineText : theme.text);
    _bubble.backgroundColor = bare ? UIColor.clearColor : CHColor(message.mine ? theme.mine : theme.incoming);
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
    BOOL _placed, _open, _overTrash, _sending, _hidden;

    UIButton *_hideAll, *_closeAll;
    UIView *_tray;
    UILabel *_empty;
    NSArray<UIButton *> *_chips;
    NSInteger _filter;              // 0 tất cả, 1 cá nhân, 2 nhóm
    UIButton *_bell;
    NSString *_shown;               // chat và số tin đang hiện, để biết khi nào cần cuộn xuống cuối
    UIView *_dim, *_card, *_header, *_headerLine, *_inputLine;
    UIScrollView *_row;
    UIImageView *_face;
    UILabel *_title, *_appName, *_note;
    UIButton *_minButton, *_openButton, *_closeButton, *_send;
    UITableView *_table;
    UITextField *_field;
    CHChat *_current;
    CGFloat _keyboard;

    BOOL _remote;                   // đang gõ bằng thanh nhập trong app

    // Gõ bằng ô nhập của hệ thống: ô đó giấu đi, chữ gõ được chép sang ô của khung chat.
    CHPrompt *_prompt;
    CHChat *_promptChat;
    UITextField *_promptField;
    UIView *_promptCover;           // phần giao diện của hệ thống đang bị giấu
    CGFloat _promptAlpha;
    NSTimer *_promptTimer;
    CFTimeInterval _promptStart;
    BOOL _promptShown;              // không giấu được nên phải để hộp của hệ thống hiện ra
    NSString *_requestID;
    CHChat *_requestChat;           // chat sẽ nhận chữ gõ từ thanh nhập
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

- (UIButton *)buttonWithSymbol:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:size] forState:UIControlStateNormal];
    button.accessibilityLabel = label;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (UIButton *)chipWithTitle:(NSString *)title index:(NSInteger)index {
    UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
    [chip setTitle:title forState:UIControlStateNormal];
    chip.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    chip.layer.cornerRadius = 17;
    chip.tag = index;
    [chip addTarget:self action:@selector(filterPicked:) forControlEvents:UIControlEventTouchUpInside];
    return chip;
}

- (void)applyTheme {
    CHTheme theme = CHCurrentTheme();
    _card.overrideUserInterfaceStyle = theme.dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    _card.backgroundColor = CHColor(theme.card);
    _header.backgroundColor = CHColor(theme.header);
    _headerLine.backgroundColor = _inputLine.backgroundColor = CHColor(theme.line);
    _title.textColor = CHColor(theme.headerText);
    _appName.textColor = CHColor(theme.headerSub);
    for (UIButton *button in @[_minButton, _openButton, _closeButton]) button.tintColor = CHColor(theme.headerText);
    _tray.backgroundColor = CHColor(theme.card);
    _empty.textColor = CHColor(theme.sub);
    _hideAll.tintColor = _closeAll.tintColor = CHColor(theme.text);
    for (UIButton *chip in _chips) {
        BOOL on = chip.tag == _filter;
        chip.backgroundColor = CHColor(on ? theme.accent : theme.incoming);
        [chip setTitleColor:on ? UIColor.whiteColor : CHColor(theme.text) forState:UIControlStateNormal];
        chip.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
    }
    _note.textColor = CHColor(theme.sub);
    _field.backgroundColor = CHColor(theme.field);
    _field.textColor = CHColor(theme.text);
    _field.tintColor = CHColor(theme.accent);
    _field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Nhập tin nhắn"
                                                                   attributes:@{NSForegroundColorAttributeName: CHColor(theme.sub)}];
    _field.keyboardAppearance = theme.dark ? UIKeyboardAppearanceDark : UIKeyboardAppearanceLight;
    _send.backgroundColor = CHColor(theme.accent);
}

- (void)buildCardIn:(UIView *)view {
    _dim = [UIView new];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    [_dim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(collapse)]];
    _row = [UIScrollView new];
    _row.showsHorizontalScrollIndicator = NO;
    _row.contentInset = UIEdgeInsetsMake(0, 6, 0, 6);
    _tray = [UIView new];
    _tray.layer.cornerRadius = 24;
    _tray.layer.cornerCurve = kCACornerCurveContinuous;
    _tray.clipsToBounds = YES;
    _empty = [UILabel new];
    _empty.font = [UIFont systemFontOfSize:13];
    _empty.textAlignment = NSTextAlignmentCenter;
    _chips = @[[self chipWithTitle:@"Tất cả" index:0], [self chipWithTitle:@"Cá nhân" index:1], [self chipWithTitle:@"Nhóm" index:2]];
    _hideAll = [self buttonWithSymbol:@"eye.slash" label:@"Ẩn tất cả" action:@selector(hideEverything)];
    _closeAll = [self buttonWithSymbol:@"xmark" label:@"Đóng tất cả" action:@selector(closeEverything)];
    for (UIView *item in _chips) [_tray addSubview:item];
    for (UIView *item in @[_hideAll, _closeAll, _row, _empty]) [_tray addSubview:item];

    _card = [UIView new];
    _card.layer.cornerRadius = 24;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.clipsToBounds = YES;
    UIView *box = _card;
    _header = [UIView new];
    _headerLine = [UIView new];
    _inputLine = [UIView new];

    _face = [UIImageView new];
    _face.contentMode = UIViewContentModeScaleAspectFill;
    _face.clipsToBounds = YES;
    _face.layer.cornerRadius = 19;
    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    _appName = [UILabel new];
    _appName.font = [UIFont systemFontOfSize:12];
    _minButton = [self buttonWithSymbol:@"chevron.down" label:@"Thu gọn" action:@selector(collapse)];
    _openButton = [self buttonWithSymbol:@"arrow.up.forward.app" label:@"Mở app" action:@selector(openCurrent)];
    _closeButton = [self buttonWithSymbol:@"trash" label:@"Xoá bong bóng này" action:@selector(removeCurrent)];

    _bell = [self buttonWithSymbol:@"bell" label:@"Tắt bong bóng chat này" action:@selector(toggleBell)];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.backgroundColor = UIColor.clearColor;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.dataSource = self;
    _table.rowHeight = UITableViewAutomaticDimension;
    _table.estimatedRowHeight = 56;
    _table.contentInset = UIEdgeInsetsMake(8, 0, 10, 0);
    _table.allowsSelection = NO;
    _table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [_table registerClass:CHMessageCell.class forCellReuseIdentifier:@"message"];

    _note = [UILabel new];
    _note.font = [UIFont systemFontOfSize:12];
    _note.textAlignment = NSTextAlignmentCenter;
    _note.numberOfLines = 2;
    _field = [UITextField new];
    _field.layer.cornerRadius = 20;
    _field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 16, 1)];
    _field.leftViewMode = UITextFieldViewModeAlways;
    _field.returnKeyType = UIReturnKeySend;
    _field.delegate = self;
    _send = [self buttonWithSymbol:@"arrow.up" label:@"Gửi" action:@selector(sendReply)];
    _send.tintColor = UIColor.whiteColor;
    _send.layer.cornerRadius = 20;

    for (UIView *item in @[_header, _headerLine, _table, _inputLine, _note, _field, _send, _minButton, _face, _title, _appName, _bell, _openButton, _closeButton]) [box addSubview:item];
    for (UIView *item in @[_dim, _tray, _card]) {
        item.hidden = YES;
        [view addSubview:item];
    }
}

#pragma mark Cập nhật

- (void)reveal {
    _hidden = NO;
    [self refresh];
}

- (void)refresh {
    if (_promptShown) {             // hộp nhập của hệ thống đang hiện: khung chat phải ẩn hẳn, không thì che mất hộp
        _window.hidden = YES;
        return;
    }
    CHStore *store = CHStore.shared;
    BOOL show = CHPrefs.enabled && store.chats.count > 0 && !CHDeviceLocked() && !_hidden;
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
    _filter = 0;
    _shown = nil;
    for (CHChat *chat in CHStore.shared.chats) chat.olderLoaded = NO;     // app có thể vừa lưu thêm tin
    _current = CHStore.shared.chats.firstObject;
    _head.hidden = YES;
    _dim.hidden = _tray.hidden = _card.hidden = NO;
    _window.frame = self.screen;
    [self reloadCard];
    _card.alpha = _dim.alpha = _tray.alpha = 0;
    _card.transform = CGAffineTransformMakeScale(0.92, 0.92);
    [UIView animateWithDuration:0.22 animations:^{
        self->_card.alpha = self->_dim.alpha = self->_tray.alpha = 1;
        self->_card.transform = CGAffineTransformIdentity;
    }];
}

- (void)collapse {
    if (!_open) return;
    _open = NO;
    [self closeRemote];
    [self stopPrompt];
    _keyboard = 0;
    [_field resignFirstResponder];
    _dim.hidden = _tray.hidden = _card.hidden = YES;
    _head.hidden = NO;
    _current = nil;
    _field.text = nil;
    [self layoutClosed];
    [CHStore.shared dropDisallowed];     // bỏ các chat vừa tắt chuông, rồi gọi lại refresh
}

- (void)reloadCard {
    if (!_open || !_current) return;
    if (_current.unread > 0) {
        [CHStore.shared markRead:_current];     // sẽ gọi lại refresh
        return;
    }
    sThemeApp = _current.app;
    for (UIView *view in _row.subviews.copy) if ([view isKindOfClass:CHTile.class]) [view removeFromSuperview];
    CGFloat x = 0;
    for (CHChat *chat in CHStore.shared.chats) {
        if (_filter != 0 && chat.group != (_filter == 2)) continue;
        CHTile *tile = [[CHTile alloc] initWithChat:chat selected:chat == _current];
        tile.frame = CGRectOffset(tile.bounds, x, 0);
        [tile addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
        [_row addSubview:tile];
        x += tile.bounds.size.width;
    }
    _row.contentSize = CGSizeMake(x, 84);
    _empty.hidden = x > 0;
    _empty.text = _filter == 2 ? @"Chưa có nhóm nào nhắn" : @"Chưa có ai nhắn riêng";

    [self applyTheme];
    _title.text = _current.title;
    _appName.text = [CHAppName(_current.app) stringByAppendingString:_current.group ? @" · Nhóm" : @""];
    BOOL allowed = [CHPrefs allowsChat:_current.key group:_current.group];
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    [_bell setImage:[UIImage systemImageNamed:allowed ? @"bell" : @"bell.slash.fill" withConfiguration:size] forState:UIControlStateNormal];
    _bell.tintColor = allowed ? CHColor(CHCurrentTheme().headerText) : UIColor.systemOrangeColor;
    _bell.accessibilityLabel = allowed ? @"Tắt bong bóng chat này" : @"Bật lại bong bóng chat này";
    [CHStore.shared prepareOlder:_current];     // tin cũ đã lưu thì hiện luôn, như trong app
    [CHStore.shared loadOlder:_current];
    _current.olderLoaded = YES;
    _face.image = _current.avatar;
    _face.image = _current.avatar;
    BOOL reply = _current.canReply;
    _field.hidden = _send.hidden = !reply || _remote;
    if (_requestID && _requestChat != _current) {      // đổi chat thì thanh nhập phải đổi người nhận theo
        if (reply) [self askRemoteWithText:nil];
        else [self closeRemote];
    }
    if (_prompt && _promptChat != _current) {
        if (reply) {
            _promptChat = _current;
            [self setPromptText:nil];
        } else {
            [self stopPrompt];
        }
    }
    if (!_sending) {
        _note.text = !allowed ? @"Đã tắt bong bóng cho chat này. Bấm chuông để bật lại." : reply ? nil : [NSString stringWithFormat:@"%@ không cho trả lời từ thông báo này. Bấm nút mở app ở góc trên để trả lời.", CHAppName(_current.app)];
    }
    [self layoutOpen];
    [_table reloadData];
    // Đang đọc tin cũ mà chỉ có ảnh hay số tin đổi thì đừng nhảy xuống cuối.
    NSString *shown = [NSString stringWithFormat:@"%@|%lu", _current.key, (unsigned long)_current.messages.count];
    if (![shown isEqualToString:_shown]) [self scrollToEnd];
    _shown = shown;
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
    CGFloat top = 60, wide = screen.size.width - 16;
    // Phần dưới là thanh nhập và bàn phím của app, cửa sổ này phải chừa ra để bấm được.
    CGRect area = CGRectMake(0, 0, screen.size.width, screen.size.height - (_remote || _prompt ? _keyboard : 0));
    if (!CGRectEqualToRect(_window.frame, area)) _window.frame = area;
    _dim.frame = area;
    _tray.frame = CGRectMake(8, top, wide, 140);
    CGFloat widths[] = {74, 82, 72}, left = 10;
    for (NSUInteger i = 0; i < _chips.count; i++) {
        _chips[i].frame = CGRectMake(left, 9, widths[i], 34);
        left += widths[i] + 6;
    }
    _closeAll.frame = CGRectMake(wide - 48, 4, 44, 44);
    _hideAll.frame = CGRectMake(wide - 92, 4, 44, 44);
    _row.frame = CGRectMake(0, 52, wide, 84);
    _empty.frame = _row.frame;
    CGFloat y = top + 140 + 8;
    CGFloat bottom = _keyboard > 0 ? _keyboard + (_remote ? 4 : 8) : 40;
    CGFloat height = MIN(screen.size.height - y - bottom, 520);
    CGRect frame = CGRectMake(8, y, wide, MAX(height, 180));
    _card.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
    _card.center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));

    CGFloat width = frame.size.width, end = frame.size.height, head = 56, line = 1 / UIScreen.mainScreen.scale;
    _header.frame = CGRectMake(0, 0, width, head);
    _headerLine.frame = CGRectMake(0, head - line, width, line);
    _minButton.frame = CGRectMake(4, 6, 44, 44);
    _face.frame = CGRectMake(50, 9, 38, 38);
    _closeButton.frame = CGRectMake(width - 48, 6, 44, 44);
    _openButton.frame = CGRectMake(width - 92, 6, 44, 44);
    _bell.frame = CGRectMake(width - 136, 6, 44, 44);
    _title.frame = CGRectMake(98, 9, width - 98 - 138, 21);
    _appName.frame = CGRectMake(98, 30, width - 98 - 138, 16);

    CGFloat input = _field.hidden ? 0 : 60;
    CGFloat note = _note.text.length ? 38 : 0;
    CGFloat low = input > 0 ? input : (note > 0 ? 10 : 0);
    _inputLine.hidden = _field.hidden;
    _inputLine.frame = CGRectMake(0, end - 60, width, line);
    _field.frame = CGRectMake(10, end - 50, width - 68, 40);
    _send.frame = CGRectMake(width - 50, end - 50, 40, 40);
    _note.frame = CGRectMake(14, end - low - note, width - 28, note);
    _table.frame = CGRectMake(0, head, width, end - head - low - note);
}

#pragma mark Nút bấm

- (void)picked:(CHTile *)tile {
    if (tile.chat == _current) return;
    _current = tile.chat;
    _field.text = nil;
    [self reloadCard];
}

- (void)filterPicked:(UIButton *)chip {
    _filter = chip.tag;
    [_row setContentOffset:CGPointMake(-_row.contentInset.left, 0) animated:NO];
    [self reloadCard];
}

- (void)toggleBell {
    if (!_current) return;
    BOOL allowed = [CHPrefs allowsChat:_current.key group:_current.group];
    [CHPrefs setRule:!allowed forChat:_current.key];
    notify_post("com.htpn.chathtpn/rules");
    [self reloadCard];
    if (!allowed && ![CHPrefs allowsChat:_current.key group:_current.group]) {
        _note.text = _current.group ? @"Chat nhóm đang tắt trong Cài đặt > ChatHTPN." : @"Chat cá nhân đang tắt trong Cài đặt > ChatHTPN.";
        [self layoutOpen];
    }
}

- (void)hideEverything {
    _hidden = YES;
    [self collapse];
}

- (void)closeEverything {
    [self collapse];
    [CHStore.shared removeAll];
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

#pragma mark Thanh nhập trong app

- (BOOL)textFieldShouldBeginEditing:(UITextField *)field {
    // Ô này chỉ để hiển thị. SpringBoard không giao bàn phím cho cửa sổ nổi một cách ổn định.
    if (_prompt || _remote) return NO;
    if (!CHFrontmostApp()) {
        [self typeInPrompt];
        return NO;
    }
    [self askRemoteWithText:field.text];
    return NO;
}

- (void)askRemoteWithText:(NSString *)text {
    NSString *app = CHFrontmostApp();
    if (!app || !_current) return;
    CHTheme theme = CHCurrentTheme();
    NSString *identifier = NSUUID.UUID.UUIDString;
    _requestID = identifier;
    _requestChat = _current;
    NSDictionary *request = @{@"id": identifier, @"app": app, @"title": _current.title ?: @"", @"draft": text ?: @"", @"text": @(theme.text), @"t": @(NSDate.date.timeIntervalSince1970),
                              @"card": @(theme.card), @"field": @(theme.field), @"sub": @(theme.sub), @"accent": @(theme.accent), @"dark": @(theme.dark)};
    NSString *path = [kCHFolder stringByAppendingPathComponent:@"nhap.json"];
    CHWriteJSON(request, path);
    notify_post(CH_INPUT_OPEN);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (![self->_requestID isEqualToString:identifier]) return;
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        if (self->_remote || !self->_open) return;
        // App không trả lời (chưa nạp tweak, hoặc bị chặn).
        CHLog(@"%@ không mở thanh nhập, dùng ô nhập hệ thống", app);
        [self closeRemote];
        [self typeInPrompt];
    });
}

#pragma mark Ô nhập của hệ thống

static UITextField *CHFindPromptField(UIView *view, int depth) {
    if (depth > 30) return nil;
    if ([view isKindOfClass:UITextField.class] && [((UITextField *)view).placeholder isEqualToString:CHPromptPlaceholder]) return (UITextField *)view;
    for (UIView *sub in view.subviews) {
        UITextField *found = CHFindPromptField(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

- (NSArray<UIWindow *> *)allWindows {
    SEL all = NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:");
    if ([UIWindow respondsToSelector:all]) return ((NSArray *(*)(id, SEL, BOOL, BOOL))objc_msgSend)(UIWindow.class, all, YES, NO);
    NSMutableArray *windows = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) if ([scene isKindOfClass:UIWindowScene.class]) [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
    return windows;
}

- (void)typeInPrompt {
    if (!_current || _prompt) return;
    _promptChat = _current;
    _promptField = nil;
    _promptShown = NO;
    _promptStart = CACurrentMediaTime();
    NSString *last = nil;
    for (CHMessage *message in _current.messages.reverseObjectEnumerator) if (!message.mine) { last = message.text; break; }
    if (last.length > 160) last = [[last substringToIndex:160] stringByAppendingString:@"…"];
    __block CHPrompt *mine = nil;
    mine = [CHPrompt askTitle:[@"Nhắn " stringByAppendingString:_current.title ?: @""] message:last text:_field.text completion:^(NSString *text) {
        if (self->_prompt != mine) return;          // đã đóng từ trước
        CHChat *chat = self->_promptChat;
        [self endPrompt];
        [self refresh];
        text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length && chat && !self->_sending) [self send:text to:chat];
        else if (text.length) self->_field.text = text;
    }];
    _prompt = mine;
    _promptTimer = [NSTimer timerWithTimeInterval:0.03 target:self selector:@selector(followPrompt) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:_promptTimer forMode:NSRunLoopCommonModes];
}

// Tìm ô nhập của hệ thống, giấu hộp chứa nó, rồi chép chữ đang gõ sang khung chat.
- (void)followPrompt {
    CFTimeInterval age = CACurrentMediaTime() - _promptStart;
    if (!_promptField && !_promptShown) {
        for (UIWindow *window in [self allWindows]) {
            if (window == _window || window == _trashWindow) continue;
            UITextField *field = CHFindPromptField(window, 0);
            if (!field) continue;
            _promptField = field;
            // Cửa sổ riêng của hộp thoại thì giấu cả cửa sổ. Không chắc thì chỉ giấu nhánh chứa hộp.
            UIView *cover = window;
            if ([NSStringFromClass(window.class) rangeOfString:@"alert|modal|transient|dialog" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location == NSNotFound && window.windowLevel <= 0) {
                cover = field;
                while (cover.superview && cover.superview != window) cover = cover.superview;
            }
            _promptCover = cover;
            _promptAlpha = cover.alpha;
            CHLog(@"Ô nhập hệ thống nằm trong %@ (mức %.0f), giấu %@", window.class, window.windowLevel, cover.class);
            break;
        }
        if (!_promptField && age > 1.2) {
            CHLog(@"Không tìm thấy ô nhập hệ thống, để hộp hiện ra");
            _promptShown = YES;
            [self refresh];
        }
        if (!_promptField) return;
    }
    if (_promptShown) return;
    _promptCover.alpha = 0.011;         // về 0 thì có thể mất bàn phím
    NSString *text = _promptField.text ?: @"";
    if (text.length > 34) text = [@"…" stringByAppendingString:[text substringFromIndex:[text rangeOfComposedCharacterSequenceAtIndex:text.length - 33].location]];
    BOOL blink = fmod(age, 1.0) < 0.6;
    text = [text stringByAppendingString:blink ? @"▏" : @"\u2009"];
    if (![_field.text isEqualToString:text]) _field.text = text;
    if (_keyboard == 0 && age > 0.6) {
        // Không nhận được khung bàn phím thì ước lượng, để khung chat không bị che.
        _keyboard = round(self.screen.size.height * 0.39);
        [UIView animateWithDuration:0.2 animations:^{ [self layoutOpen]; }];
        [self scrollToEnd];
    }
}

- (void)setPromptText:(NSString *)text {
    _promptField.text = text ?: @"";
    [_promptField sendActionsForControlEvents:UIControlEventEditingChanged];
}

- (void)endPrompt {
    [_promptTimer invalidate];
    _promptTimer = nil;
    _promptCover.alpha = _promptAlpha > 0.02 ? _promptAlpha : 1;      // cửa sổ này còn dùng cho hộp thoại khác của iOS
    _promptCover = nil;
    _promptField = nil;
    _promptChat = nil;
    _promptShown = NO;
    _prompt = nil;
    _keyboard = 0;
    _field.text = nil;
    if (_open) [UIView animateWithDuration:0.2 animations:^{ [self layoutOpen]; }];
}

- (void)stopPrompt {
    if (!_prompt) return;
    CHPrompt *prompt = _prompt;
    UIView *cover = _promptCover;
    [self endPrompt];
    [prompt cancel];
    // Giấu tiếp trong lúc hộp đang đóng để không thấy nó nháy lên.
    if (!cover) return;
    cover.alpha = 0.011;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_promptCover != cover) cover.alpha = 1;
    });
}

- (void)closeRemote {
    if (!_requestID && !_remote) return;
    _requestID = nil;
    _requestChat = nil;
    if (_remote) _keyboard = 0;
    _remote = NO;
    [NSFileManager.defaultManager removeItemAtPath:[kCHFolder stringByAppendingPathComponent:@"nhap.json"] error:nil];
    notify_post(CH_INPUT_CLOSE);
}

- (void)inputHeightChanged:(CGFloat)height {
    if (height <= 0 || height > self.screen.size.height * 0.75) {
        if (!_remote) return;
        _requestID = nil;
        _requestChat = nil;
        _remote = NO;
        _keyboard = 0;
    } else {
        if (!_open || !_requestID) {
            notify_post(CH_INPUT_CLOSE);
            return;
        }
        _remote = YES;
        _keyboard = height;
    }
    if (!_open || !_current) return;
    _field.text = nil;
    _field.hidden = _send.hidden = _remote || !_current.canReply;
    [UIView animateWithDuration:0.2 animations:^{ [self layoutOpen]; }];
    [self scrollToEnd];
}

- (void)inputSent {
    NSString *path = [kCHFolder stringByAppendingPathComponent:@"gui.json"];
    NSDictionary *sent = CHReadJSON(path);
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    NSString *text = CHString(sent[@"text"]);
    // Mã phải đúng lần mở thanh nhập hiện tại, để không bao giờ gửi nhầm người.
    if (!text || !_requestChat || ![sent[@"id"] isEqual:_requestID]) return;
    if (_sending) {
        [self askRemoteWithText:text];
        return;
    }
    [self send:text to:_requestChat];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [self sendReply];
    return NO;
}

- (void)sendReply {
    if (_prompt) {
        NSString *typed = [_promptField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (typed.length == 0 || !_promptChat || _sending) return;
        [self setPromptText:nil];           // giữ bàn phím mở để nhắn tiếp
        [self send:typed to:_promptChat];
        return;
    }
    NSString *text = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    CHChat *chat = _current;
    if (text.length == 0 || !chat || _sending) return;
    _field.text = nil;
    [self send:text to:chat];
}

- (void)send:(NSString *)text to:(CHChat *)chat {
    _sending = YES;
    _send.enabled = NO;
    _note.text = @"Đang gửi…";
    [self layoutOpen];
    [CHStore.shared reply:text to:chat completion:^(BOOL accepted) {
        self->_sending = NO;
        self->_send.enabled = YES;
        if (self->_open && self->_current == chat) {
            [self reloadCard];
            if (!accepted) {
                // Trả chữ lại ô nhập để không mất tin
                if (self->_remote) [self askRemoteWithText:text];
                else if (self->_prompt) [self setPromptText:text];
                else if (self->_field.text.length == 0) self->_field.text = text;
                self->_note.text = @"Chưa chắc đã gửi được. Bấm nút mở app ở góc trên để kiểm tra trước khi gửi lại.";
                [self layoutOpen];
            }
        }
    }];
}

#pragma mark Bàn phím và bảng

- (void)keyboardMoved:(NSNotification *)note {
    if (!_open || _remote || !_prompt || _promptShown) return;
    CGRect frame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat height = self.screen.size.height - frame.origin.y;
    if (height < 80) return;            // đang hạ xuống, endPrompt sẽ dọn
    _keyboard = height;
    [self moveForKeyboard:note];
}

- (void)keyboardHidden:(NSNotification *)note {
    if (!_open || _remote || _prompt || _keyboard == 0) return;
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
    if (path.row < (NSInteger)_current.messages.count) [cell showMessage:_current.messages[path.row] after:path.row > 0 ? _current.messages[path.row - 1] : nil in:_current];
    return cell;
}

@end
