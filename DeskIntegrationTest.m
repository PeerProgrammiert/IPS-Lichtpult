#import "DeskSession.h"
#include <assert.h>
#include <sys/socket.h>
#include <unistd.h>

// Exercise the packaged artwork and the real AppKit target/action and DMX encoder.
// Only the receiving end of the serial link is replaced by a local socket.
static int wire[2];
static uint8_t first[512], last[512];
static int frames;
static int fakeOpen(const char *path) { assert(!strcmp(path,"local-socket")); return wire[0]; }
static void fakeClose(int fd) { assert(fd==wire[0]); }
static int capture(int fd,const uint8_t *slots) {
    uint8_t packet[518];
    assert(!DMXProOutput.sendSlots(fd,slots));
    assert(recv(wire[1],packet,sizeof packet,MSG_WAITALL)==sizeof packet);
    assert(!memcmp(packet,(uint8_t[]){0x7e,6,1,2,0},5) && packet[517]==0xe7);
    @synchronized(Controller.class) {
        memcpy(last,packet+5,512);
        assert(!last[15] && !last[16]);
        if (!frames++) memcpy(first,last,512);
    }
    return 0;
}
static void tick(double seconds) {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}
static void checkFrame(int left,int right,BOOL dark) {
    @synchronized(Controller.class) {
        assert(last[0]==left && last[2]==right);
        if (dark) assert(!memcmp(last+5,(uint8_t[10]){0},10));
    }
}
static void click(NSWindow *window, NSInteger tag) {
    NSButton *button=(NSButton *)[window.contentView viewWithTag:tag];
    assert([button isKindOfClass:NSButton.class]);
    [button performClick:nil];
}
static NSEvent *mouse(NSView *view, NSEventType type, NSPoint point) {
    return [NSEvent mouseEventWithType:type location:[view convertPoint:point toView:nil]
                         modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                          windowNumber:view.window.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
}
static void drag(NSSlider *slider,NSPoint from,NSPoint to) {
    [slider mouseDown:mouse(slider,NSEventTypeLeftMouseDown,from)];
    [slider mouseDragged:mouse(slider,NSEventTypeLeftMouseDragged,to)];
    [slider mouseUp:mouse(slider,NSEventTypeLeftMouseUp,to)];
    tick(.07);
}
int main(int argc,char **argv) { @autoreleasepool {
    assert(argc==3 || argc==4);
    BOOL restart=argc==4;
    [NSApplication sharedApplication];
    NSURL *art=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
    NSURL *profile=[[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[2]] isDirectory:YES]
                    URLByAppendingPathComponent:@"test.plist"];
    assert(socketpair(AF_UNIX,SOCK_STREAM,0,wire)==0);
    Controller *c=[[Controller alloc] initWithAdapter:(OutputAdapter){fakeOpen,capture,fakeClose} profileURL:profile];
    [c connect:@"local-socket"];
    uint8_t expected[512]={0}; expected[0]=restart?1:96; expected[2]=restart?170:136;
    assert(!memcmp(first,expected,512));
    DeskSession *desk=[DeskSession new]; __block BOOL ended=NO; NSError *error=nil;
    assert([desk start:art controller:c ended:^{ [c disconnect]; ended=YES; } error:&error]);
    NSWindow *window=desk.window;
    NSSlider *left=(NSSlider *)[window.contentView viewWithTag:10];
    NSSlider *right=(NSSlider *)[window.contentView viewWithTag:11];
    NSSlider *dim=(NSSlider *)[window.contentView viewWithTag:12];
    assert(left.integerValue==expected[0] && right.integerValue==255-expected[2] && dim.integerValue==96);
    if (!restart) {
        for (int pad=1;pad<=8;pad++) {
            click(window,pad); assert(c.activePad==pad);
            click(window,pad); assert(c.activePad==0); checkFrame(96,136,YES);
        }
        click(window,5);
        drag(left,NSMakePoint(75,18),NSMakePoint(0,18));
        checkFrame(1,208,YES);
        drag(right,NSMakePoint(100,18),NSMakePoint(0,18)); checkFrame(1,255,YES);
        drag(right,NSMakePoint(13,18),NSMakePoint(206,18)); checkFrame(1,0,YES);
        drag(right,NSMakePoint(193,18),NSMakePoint(73,18)); checkFrame(1,170,YES);
        drag(dim,NSMakePoint(90,90),NSMakePoint(90,-50));
        click(window,1);
        @synchronized(Controller.class) { assert(last[5]==255 && last[9]==255); }
        click(window,9); checkFrame(1,170,YES);
        click(window,14); assert(right.hidden); click(window,14); assert(!right.hidden);
        click(window,13); assert([c.saveNotice containsString:@"links 1 / rechts 170"]);
        drag(left,NSMakePoint(13,18),NSMakePoint(206,18)); checkFrame(255,170,YES);
        // Closing a lit desk must black out before releasing the port.
        click(window,1);
    }
    // An offscreen capture checks the composed desk without activating a test window.
    NSView *view=window.contentView;
    NSBitmapImageRep *rep=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    assert(rep.pixelsWide>=920);
    if (!restart) assert([[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
                          writeToFile:@"build/Pult-Vorschau.png" atomically:YES]);
    [window close]; assert(ended && !c.connected);
    checkFrame(restart?1:255,170,YES);
    [desk stop]; close(wire[0]); close(wire[1]);
    puts(restart?"PASS · saved positions and dark first frame on cold restart":"PASS · native desk, pads, inverted tilt, dimmer, takeover, save, info, close to black");
}}
