#import <UIKit/UIKit.h>

// YES nếu đang mở một đoạn chat. Không đọc được phần nào thì phần đó là nil.
BOOL CHZaloChat(UIWindowScene *scene, NSString **name, NSString **link);
BOOL CHMessChat(UIWindowScene *scene, NSString **name, UIImage *(^*photo)(void));

NSString *HTCleanTitle(NSString *text);
void HTCollectText(UIView *view, UIWindow *window, CGFloat bottom, NSMutableArray *out, int *budget);
BOOL HTLooksLikePhoto(UIImage *image);
UIImage *HTPhotoInside(UIView *view, int depth);
UIImage *HTWithoutDot(UIImage *image, BOOL pair);
