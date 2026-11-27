#import "Controller.h"
#include <errno.h>
#include <string.h>
#include <time.h>
static double now(void) { return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e9; }
@implementation Controller {
    OutputAdapter _adapter;
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    Engine _state;
    int _fd;
    NSURL *_profileURL;
    NSString *_saveNotice;
    NSString *_message;
}
- (instancetype)initWithAdapter:(OutputAdapter)adapter {
    return [self initWithAdapter:adapter profileURL:nil];
}
static BOOL isDMXValue(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
        [value doubleValue] == [value integerValue] &&
        [value integerValue] >= 0 && [value integerValue] <= 255;
}
- (instancetype)initWithAdapter:(OutputAdapter)adapter profileURL:(NSURL *)profileURL {
    if ((self = [super init])) {
        _adapter = adapter;
        _queue = dispatch_queue_create("minispider.output", DISPATCH_QUEUE_SERIAL);
        _fd = -1;
        _state = initial();
        _profileURL = profileURL;
        NSDictionary *pair = profileURL ? [NSDictionary dictionaryWithContentsOfURL:profileURL error:NULL] : nil;
        if (isDMXValue(pair[@"left"]) && isDMXValue(pair[@"right"])) {
            _state.left = _state.lastLeft = leftPosition([pair[@"left"] unsignedCharValue]);
            _state.right = _state.lastRight = [pair[@"right"] unsignedCharValue];
        }
        _message = @"Bereit · Ausgang geschlossen";
    }
    return self;
}
- (BarPositions)positions {
    __block BarPositions pair;
    dispatch_sync(_queue, ^{ pair = (BarPositions){self->_state.left, self->_state.right}; });
    return pair;
}
- (BOOL)savePositions {
    if (!_profileURL || !self.connected) return NO;
    BarPositions pair = self.positions;
    NSError *error = nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *record = @{@"left": @(pair.left), @"right": @(pair.right)};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0
                                                              options:0 error:&error];
    BOOL ok = data && [fm createDirectoryAtURL:_profileURL.URLByDeletingLastPathComponent
                   withIntermediateDirectories:YES attributes:nil error:&error]
                   && [data writeToURL:_profileURL options:NSDataWritingAtomic error:&error];
    _saveNotice = ok ? [NSString stringWithFormat:@"Default gespeichert · links %u / rechts %u", pair.left, pair.right]
                     : [@"Speichern fehlgeschlagen · " stringByAppendingString:error.localizedDescription];
    return ok;
}
- (NSString *)saveNotice { return _saveNotice ?: @""; }
- (void)closeOutput {
    blackout(&_state);
    if (_timer) { dispatch_source_cancel(_timer); _timer = nil; }
    if (_fd >= 0) { _adapter.closePort(_fd); _fd = -1; }
}
- (void)send {
    if (_fd < 0) return;
    uint8_t slots[512];
    frame(&_state, now(), slots);
    if (_adapter.sendSlots(_fd, slots) < 0) {
        _message = [NSString stringWithFormat:@"USB-Ausgabe unterbrochen (%s) · erneut verbinden", strerror(errno)];
        [self closeOutput];
    }
}
- (void)connect:(NSString *)path {
    dispatch_sync(_queue, ^{
        if (self->_fd >= 0 || !path.length) return;
        blackout(&self->_state);
        self->_fd = self->_adapter.openPort(path.fileSystemRepresentation);
        if (self->_fd < 0) {
            int reason = errno;
            if (reason == EBUSY || reason == EWOULDBLOCK) {
                self->_message = @"Kabel belegt. In der anderen App freigeben und erneut verbinden.";
            } else if (reason == ENOENT || reason == ENXIO || reason == ENODEV) {
                self->_message = @"Kabel getrennt. Kabel anschließen und erneut verbinden.";
            } else {
                self->_message = [NSString stringWithFormat:@"Kabel lässt sich nicht öffnen (%s). Anschluss prüfen.", strerror(reason)];
            }
            return;
        }
        [self send];
        if (self->_fd < 0) return;
        self->_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self->_queue);
        dispatch_source_set_timer(self->_timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC/30),
                                  NSEC_PER_SEC/30, NSEC_PER_MSEC);
        dispatch_source_set_event_handler(self->_timer, ^{ [self send]; });
        dispatch_resume(self->_timer);
    });
}
- (void)disconnect {
    dispatch_sync(_queue, ^{
        if (self->_fd < 0) return;
        blackout(&self->_state);
        [self send];
        if (self->_fd >= 0) self->_message = @"Getrennt · Dunkelbefehl gesendet";
        [self closeOutput];
    });
}
- (void)off { dispatch_sync(_queue, ^{ blackout(&self->_state); [self send]; }); }
- (BOOL)playPad:(int)pad fromStream:(BOOL)fromStream {
    __block BOOL accepted=NO;
    dispatch_sync(_queue, ^{
        if (self->_fd<0 || pad<1 || pad>9) return;
        double time=now();
        Engine *state=&self->_state;
        BOOL sameActive=(state->look==FLASH && pad==8) || (state->look==PROGRAM && pad==state->pad);
        accepted=YES;
        if (fromStream && sameActive && time<state->deadline) return;
        startPad(state,pad,time);
        [self send];
        accepted=self->_fd>=0;
        if (pad!=8 || state->look!=FLASH) return;
        double deadline=state->deadline;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, StrobeSeconds * NSEC_PER_SEC), self->_queue, ^{
            if (self->_fd>=0 && self->_state.look==FLASH && self->_state.deadline==deadline) {
                blackout(&self->_state);
                [self send];
            }
        });
    });
    return accepted;
}
- (void)playPad:(int)pad { [self playPad:pad fromStream:NO]; }
- (BOOL)triggerStreamPad:(int)pad { return [self playPad:pad fromStream:YES]; }
- (void)strobe { [self playPad:8]; }
- (void)blue { dispatch_sync(_queue, ^{
    if (self->_fd < 0 || self->_state.look == FLASH) return;
    if (self->_state.look == BLUE) blackout(&self->_state);
    else self->_state.look = BLUE;
    [self send];
}); }
- (void)position:(uint8_t)value left:(BOOL)left { dispatch_sync(_queue, ^{
    if (self->_state.look == FLASH || self->_fd < 0) return;
    manualPosition(&self->_state, value, left);
}); }
- (void)brightness:(uint8_t)value { dispatch_sync(_queue, ^{ self->_state.level = value; }); }
- (NSString *)status {
    __block NSString *s;
    dispatch_sync(_queue, ^{ if (self->_fd < 0) { s = self->_message; return; }
        NSString *mode = @[@"Verbunden · dunkel", @"Verbunden · Blau", @"STROBO aktiv", @"Verbunden · Szene aktiv"][self->_state.look];
        s = [NSString stringWithFormat:@"%@ · DMX links %u / rechts %u", mode, self->_state.lastLeft, self->_state.lastRight];
    });
    return s;
}
- (BOOL)connected { __block BOOL b; dispatch_sync(_queue, ^{ b = self->_fd >= 0; }); return b; }
- (BOOL)flashing { __block BOOL b; dispatch_sync(_queue, ^{ b = self->_state.look == FLASH; }); return b; }
- (int)activePad {
    __block int pad=0;
    dispatch_sync(_queue, ^{
        if (self->_state.look==FLASH) pad=8;
        else if (self->_state.look==PROGRAM) pad=self->_state.pad;
    });
    return pad;
}
@end
