#import <Cocoa/Cocoa.h>
#import "Controller.h"

@interface DeskSession : NSObject <NSWindowDelegate>
@property (nonatomic, readonly) NSWindow *window;
- (BOOL)start:(NSURL *)art controller:(Controller *)controller ended:(void (^)(void))ended error:(NSError **)error;
- (void)refresh;
- (void)stop;
@end
