#import <UIKit/UIKit.h>
#import <notify.h>
#import "WDHost.h"
#import "WDUtil.h"
#import "WDWindow.h"

__attribute__((constructor)) static void WDInit(void) {
    @autoreleasepool {
        WDLog(@"Bản thử %@ khởi động trên iOS %@", WD_VERSION, NSProcessInfo.processInfo.operatingSystemVersionString);
        void (^refresh)(int) = ^(int token) {
            @try {
                static dispatch_once_t once;
                // Tắt trong Cài đặt thì không đụng gì tới SpringBoard.
                if (WDEnabled()) dispatch_once(&once, ^{ WDInstallHooks(); });
                [WDWindow.shared refresh];
            } @catch (NSException *exception) { WDLog(@"Lỗi: %@", exception); }
        };
        int token;
        notify_register_dispatch("com.htpn.chathtpncuaso/reload", &token, dispatch_get_main_queue(), refresh);
        notify_register_dispatch("com.apple.springboard.lockstate", &token, dispatch_get_main_queue(), refresh);
        // Đợi SpringBoard dựng xong màn hình.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ refresh(0); });
    }
}
