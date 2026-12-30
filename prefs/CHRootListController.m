#import "CHPreferences.h"
#import "CHChatListController.h"
#import <notify.h>

@interface CHRootListController : PSListController
@end

@implementation CHRootListController

- (NSMutableArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}

- (void)test {
    notify_post("com.htpn.chathtpn/test");
}

- (void)showAgain {
    notify_post("com.htpn.chathtpn/show");
}

- (void)chooseChats {
    [self.navigationController pushViewController:[CHChatListController new] animated:YES];
}

- (void)clearHistory {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Xoá tin nhắn đã lưu?"
        message:@"Chỉ xoá bản lưu của bong bóng. Tin trong Zalo và Messenger vẫn còn." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Xoá hết" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        notify_post("com.htpn.chathtpn/clear");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)shareLog {
    NSURL *url = [NSURL fileURLWithPath:@"/var/mobile/Library/Preferences/ChatHTPN.log"];
    UIViewController *sheet;
    if ([url checkResourceIsReachableAndReturnError:nil]) {
        sheet = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    } else {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Chưa có nhật ký"
            message:@"Tweak chưa chạy lần nào. Hãy respring rồi thử lại." preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
        sheet = alert;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

@end
