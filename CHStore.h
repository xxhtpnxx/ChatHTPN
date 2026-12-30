#import <UIKit/UIKit.h>

@interface CHMessage : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *sender;       // chỉ có trong nhóm
@property (nonatomic, copy) NSString *text;
@property (nonatomic, strong) NSDate *date;         // có thể nil với tin cũ đọc từ app
@property (nonatomic) BOOL mine;
@property (nonatomic, copy) NSString *imagePath;    // ảnh, file, sticker chụp từ app
@property (nonatomic) double seenAt;                // lúc thấy trong app, 0 nếu đến từ thông báo
@property (nonatomic, strong) UIImage *image;       // ảnh kèm thông báo
@end

@interface CHChat : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *app;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) UIImage *avatar;
@property (nonatomic) BOOL realAvatar;
@property (nonatomic, strong) NSMutableArray<CHMessage *> *messages;
@property (nonatomic) NSInteger unread;
@property (nonatomic) BOOL group;
@property (nonatomic, copy) NSArray<CHMessage *> *older;     // tin cũ đã lưu, chưa đưa vào messages
@property (nonatomic) BOOL olderLoaded;
@property (nonatomic, strong) id request;           // NCNotificationRequest mới nhất
@property (nonatomic, readonly) BOOL canReply;
@end

// Các cuộc trò chuyện nhận từ thông báo. Chỉ giữ trong bộ nhớ, respring là hết. Chỉ gọi trên main thread.
@interface CHStore : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSArray<CHChat *> *chats;       // mới nhất trước
@property (nonatomic, readonly) NSInteger unread;
@property (nonatomic, copy) void (^onChange)(CHChat *incoming);

- (void)receive:(id)request;
- (void)modify:(id)request;
- (void)withdraw:(id)request;
- (void)markRead:(CHChat *)chat;
- (void)removeChat:(CHChat *)chat;
- (void)removeAll;
- (void)dropDisallowed;
- (void)addTestChat;
- (void)prepareOlder:(CHChat *)chat;                // tìm tin cũ đã lưu
- (NSInteger)loadOlder:(CHChat *)chat;              // đưa tin cũ lên đầu, trả về số tin thêm
- (void)clearHistory;
+ (UIImage *)faceOf:(NSString *)name app:(NSString *)app;       // ảnh đã lưu, không có thì chữ cái đầu
- (void)replyAnswered;                              // Zalo/Messenger báo đã nhận câu trả lời
- (void)readMeta;                                   // tên và loại chat do Zalo/Messenger báo sang
- (void)reloadFaces;        // có ảnh mới từ Zalo/Messenger

- (void)reply:(NSString *)text to:(CHChat *)chat completion:(void (^)(BOOL accepted))completion;
- (void)open:(CHChat *)chat;
@end
