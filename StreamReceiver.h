#import <Foundation/Foundation.h>

@interface StreamReceiver : NSObject
// All methods and callbacks run on the main queue.
- (instancetype)initWithPort:(uint16_t)port token:(NSString *)token;
- (NSString *)linkForPad:(int)pad;
@property (nonatomic, readonly) BOOL ready;
@property (nonatomic, copy) void (^statusChanged)(NSString *message);
- (void)start:(BOOL (^)(int pad))trigger;
- (void)stop;
@end
