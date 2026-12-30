#import "CHPreferences.h"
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
