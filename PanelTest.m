#define MINISPIDER_PANEL_TEST
#import "Panel.m"
#include <assert.h>
#include <unistd.h>

// Run the native slider target/actions against the actual USB encoder and a
// local socket. No serial device is enumerated or opened in this executable.
#include <sys/socket.h>
static int endpoints[2];
static int fakeOpen(const char *s) { assert(!strcmp(s,"software")); return endpoints[0]; }
static void fakeClose(int fd) { close(fd); }
static void change(NSSlider *slider, int value) {
    slider.integerValue = value;
    assert([slider sendAction:slider.action to:slider.target]);
}
static void checkWire(int left, int right, int level) {
    uint8_t expected[518] = {0x7e,6,1,2,0};
    expected[5] = left;
    expected[7] = right;
    expected[10] = level;
    expected[14] = expected[18] = 255;
    // A previous tick can already be waiting. Require consecutive steady frames.
    int steady = 0;
    for (int i=0; i<12 && steady<3; i++) {
        uint8_t wire[518];
        expected[517]=0xe7;
        assert(recv(endpoints[1],wire,sizeof wire,MSG_WAITALL)==sizeof wire);
        steady = memcmp(wire,expected,sizeof wire) ? 0 : steady+1;
    }
    assert(steady == 3);
}
int main(void) { @autoreleasepool {
    alarm(10);
    [NSApplication sharedApplication];
    assert(socketpair(AF_UNIX,SOCK_STREAM,0,endpoints)==0);
    Panel *panel=[[Panel alloc] initWithAdapter:(OutputAdapter){fakeOpen,DMXProOutput.sendSlots,fakeClose} profileURL:nil];
    [panel setValue:[NSStackView new] forKey:@"stack"];
    NSSlider *left=[panel slider:@"Links" initial:96], *right=[panel slider:@"Rechts" initial:136];
    NSSlider *level=[panel slider:@"Helligkeit" initial:96];
    [panel setValue:left forKey:@"left"]; [panel setValue:right forKey:@"right"]; [panel setValue:level forKey:@"level"];
    NSMapTable *labels=[panel valueForKey:@"readouts"];
    Controller *c=[panel valueForKey:@"controller"];
    [c connect:@"software"]; [c blue];
    checkWire(96,136,96);
    change(left,112); checkWire(112,136,96);
    change(right,0); checkWire(112,255,96);
    change(right,255); checkWire(112,0,96);
    change(right,135); checkWire(112,120,96);
    for (NSNumber *n in @[@255,@160,@96,@32,@0]) {
        change(level,n.intValue); checkWire(112,120,n.intValue);
        assert([[labels objectForKey:level] integerValue]==n.intValue);
    }
    assert([[labels objectForKey:left] integerValue]==112);
    assert([[labels objectForKey:right] integerValue]==120);
    [c disconnect]; close(endpoints[1]);
    puts("PASS: AppKit actions and displayed slider values match steady 518-byte frames, independently per control");
}}
