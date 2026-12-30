#import <UIKit/UIKit.h>

// Bong bóng nép ở mép màn hình. Chạm thì xòe thành cột các app.
@interface WDDock : NSObject
@property (nonatomic, copy) void (^onPick)(NSString *bundleID);
@property (nonatomic, copy) NSString *current;      // app hiện trên bong bóng
- (void)setVisible:(BOOL)visible animated:(BOOL)animated;
@end

UIWindow *WDMakeWindow(UIWindowLevel level);
