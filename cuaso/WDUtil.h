#import <UIKit/UIKit.h>

// Gọi hàm private an toàn: thiếu hàm hoặc sai kiểu thì trả nil/NO, không làm sập SpringBoard.
id WDGet(id object, NSString *selectorName);
BOOL WDFlag(id object, NSString *selectorName, BOOL fallback);
void WDSetFlag(id object, NSString *selectorName, BOOL value);
void WDCall(id object, NSString *selectorName);
BOOL WDHook(const char *className, NSString *selectorName, unsigned int arguments, IMP hook, void *original);

void WDLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
NSString *WDLogText(void);

NSString *WDFrontmostApp(void);
BOOL WDEnabled(void);
void WDSetEnabled(BOOL enabled);
BOOL WDEnabledCached(void);          // không đọc lại từ đĩa
NSArray<NSString *> *WDStrings(NSString *key);
void WDSetStrings(NSString *key, NSArray<NSString *> *values);

NSString *WDAppName(NSString *bundleID);     // nil nếu chưa cài
UIImage *WDAppIcon(NSString *bundleID);
NSInteger WDAppBadge(NSString *bundleID);
NSArray<NSDictionary *> *WDInstalledApps(void);     // {id, name}

double WDNumber(NSString *key, double fallback);
void WDSetNumber(NSString *key, double value);
