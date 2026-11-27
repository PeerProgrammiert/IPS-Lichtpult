#import <Cocoa/Cocoa.h>
#import "Controller.h"

@interface ConnectStream : NSObject
- (instancetype)initWithController:(Controller *)controller titles:(NSArray<NSString *> *)titles;
- (void)show;
- (void)stop;
@end
