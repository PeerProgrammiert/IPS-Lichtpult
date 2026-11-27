#import <Foundation/Foundation.h>

// Main-queue receiver for the manual preview of the existing IPS action.
@interface TikFinityPreview : NSObject
@property(nonatomic,copy) void (^statusChanged)(BOOL ready, NSString *message);
- (void)start:(BOOL (^)(void))preview;
- (void)stop;
@end
