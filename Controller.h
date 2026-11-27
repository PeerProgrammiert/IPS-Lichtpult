#import <Foundation/Foundation.h>
#import "Engine.h"
#import "USB.h"
typedef struct { uint8_t left, right; } BarPositions;
@interface Controller : NSObject
- (instancetype)initWithAdapter:(OutputAdapter)adapter;
- (instancetype)initWithAdapter:(OutputAdapter)adapter profileURL:(NSURL *)profileURL;
- (BarPositions)positions;
- (BOOL)savePositions;
- (NSString *)saveNotice;
- (void)connect:(NSString *)path;
- (void)disconnect;
- (void)blue;
- (BOOL)triggerStreamPad:(int)pad;
- (void)playPad:(int)pad;
- (void)strobe;
- (void)off;
- (void)position:(uint8_t)value left:(BOOL)left;
- (void)brightness:(uint8_t)value;
- (NSString *)status;
- (BOOL)connected;
- (BOOL)flashing;
- (int)activePad;
@end
