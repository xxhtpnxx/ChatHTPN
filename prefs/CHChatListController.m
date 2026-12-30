#import "CHChatListController.h"
#import <notify.h>

#define DOMAIN_NAME CFSTR("com.htpn.chathtpn")

static id CHRead(NSString *key, Class type) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, DOMAIN_NAME));
    return [value isKindOfClass:type] ? value : nil;
}

@implementation CHChatListController {
    NSArray<NSArray<NSString *> *> *_sections;      // nhóm, cá nhân
    NSDictionary<NSString *, NSDictionary *> *_chats;
    BOOL _newGroupsOff;
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Chọn nhóm và chat";
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    CFPreferencesAppSynchronize(DOMAIN_NAME);
    _newGroupsOff = [CHRead(@"newGroupsOff", NSNumber.class) boolValue];
    NSMutableDictionary *chats = [NSMutableDictionary dictionary];
    NSDictionary *all = CHRead(@"chats", NSDictionary.class);
    for (NSString *key in all) {
        NSDictionary *info = all[key];
        if ([info isKindOfClass:NSDictionary.class] && [info[@"n"] isKindOfClass:NSString.class] && [info[@"a"] isKindOfClass:NSString.class]) chats[key] = info;
    }
    _chats = chats;
    NSMutableArray *groups = [NSMutableArray array], *users = [NSMutableArray array];
    for (NSString *key in [chats.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [chats[a][@"n"] localizedCaseInsensitiveCompare:chats[b][@"n"]];
    }]) {
        NSDictionary *info = chats[key];
        BOOL group = info[@"g"] ? [info[@"g"] boolValue] : [info[@"p"] integerValue] >= 2;
        [group ? groups : users addObject:key];
    }
    _sections = @[groups, users];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return _sections[section].count; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return section == 0 ? @"Nhóm" : @"Cá nhân"; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"Nhóm hiện ra ở đây khi có tin mới, hoặc khi bạn mở nhóm đó trong Zalo. Chat đã tắt thì không hiện bong bóng và không lưu tin.";
    return @"Nhóm nằm nhầm ở mục này thì vẫn tắt được như thường.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"chat"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"chat"];
    NSString *key = _sections[path.section][path.row], *app = _chats[key][@"a"];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.text = _chats[key][@"n"];
    cell.detailTextLabel.text = @{@"vn.com.vng.zingalo": @"Zalo", @"com.facebook.Messenger": @"Messenger", @"ph.telegra.Telegraph": @"Telegram",
                                  @"com.apple.MobileSMS": @"Tin nhắn", @"net.whatsapp.WhatsApp": @"WhatsApp"}[app] ?: app;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    UISwitch *toggle = [cell.accessoryView isKindOfClass:UISwitch.class] ? (UISwitch *)cell.accessoryView : nil;
    if (!toggle) {
        toggle = [UISwitch new];
        [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }
    id rule = [CHRead(@"rules", NSDictionary.class) objectForKey:key];
    toggle.on = [rule isKindOfClass:NSNumber.class] ? [rule boolValue] : !(path.section == 0 && _newGroupsOff);
    toggle.accessibilityLabel = cell.textLabel.text;
    return cell;
}

- (void)toggled:(UISwitch *)toggle {
    NSIndexPath *path = [self.tableView indexPathForRowAtPoint:[toggle convertPoint:CGPointMake(1, 1) toView:self.tableView]];
    if (!path) return;
    CFPreferencesAppSynchronize(DOMAIN_NAME);
    NSMutableDictionary *rules = [NSMutableDictionary dictionaryWithDictionary:CHRead(@"rules", NSDictionary.class) ?: @{}];
    rules[_sections[path.section][path.row]] = @(toggle.on);
    CFPreferencesSetAppValue(CFSTR("rules"), (__bridge CFPropertyListRef)rules, DOMAIN_NAME);
    CFPreferencesAppSynchronize(DOMAIN_NAME);
    notify_post("com.htpn.chathtpn/reload");
}

@end
