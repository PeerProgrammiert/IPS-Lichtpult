#import "Controller.h"
#include <assert.h>
#include <stdatomic.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>

static uint8_t last[512];
static NSLock *lock;
static atomic_bool broken;
static atomic_int opened, closed;
static int mockOpen(const char *path) { assert(!strcmp(path,"fake")); opened++; return 42; }
static int mockSend(int fd, const uint8_t *s) {
    assert(fd == 42);
    if (broken) { errno = EIO; return -1; }
    [lock lock]; memcpy(last,s,512); [lock unlock];
    return 0;
}
static void check(Look look, int left, int right, int brightness) {
    uint8_t expected[512] = {0};
    expected[0] = left; expected[2] = right;
    if (look == BLUE) { expected[5] = brightness; expected[9] = expected[13] = 255; }
    if (look == FLASH) memset(expected + 5, 255, 10);
    [lock lock]; assert(!memcmp(expected,last,512)); [lock unlock];
}
static void mockClose(int fd) { assert(fd == 42); closed++; }
int main(void) { @autoreleasepool {
    lock = [NSLock new];
    Engine e = initial();
    uint8_t s[512];
    startPad(&e,1,0);
    frame(&e,.999,s);
    assert(s[5]==e.level && s[9]==255 && s[13]==255);
    frame(&e,1,s);
    assert(e.look==DARK && !memcmp(s+5,(uint8_t[10]){0},10));
    assert(s[0]==e.left && s[2]==e.right);
    trigger(&e,1);
    frame(&e,1.999,s); assert(s[6] == 255);
    frame(&e,2,s); assert(!s[5] && !s[6] && !s[7] && e.look == DARK);
    startPad(&e,5,10);
    frame(&e,10.5,s); assert(s[0]==48 && s[2]==208);
    startPad(&e,8,10.5); frame(&e,11,s); assert(s[0]==48 && s[2]==208 && s[6]==255);
    startPad(&e,9,11); frame(&e,11,s); assert(s[0]==96 && s[2]==136 && !s[5] && !s[6]);
    for (int pad=1; pad<=8; pad++) {
        startPad(&e,pad,20); startPad(&e,pad,20.1); frame(&e,20.1,s);
        assert(e.look==DARK && !memcmp(s+5,(uint8_t[10]){0},10) && s[0]==96 && s[2]==136);
        startPad(&e,pad,21); startPad(&e,pad,50); frame(&e,50.1,s);
        assert(s[5]>0); blackout(&e);
    }
    for (int left=0; left<=1; left++) {
        startPad(&e,5,60); frame(&e,61.2,s);
        assert(s[0]==144 && s[2]==88);
        for (int i=0; i<120; i++) {
            manualPosition(&e,i,left); frame(&e,61.2+i/30.,s);
            assert(s[0]==(left?(i==0?1:i):144) && s[2]==(left?88:i) && e.look==DARK);
        }
        blackout(&e); frame(&e,66,s); assert(s[0]==e.left && s[2]==e.right);
    }
    int p[2]; assert(pipe(p) == 0);
    for (int i=0;i<512;i++) s[i]=(uint8_t)i;
    assert(!DMXProOutput.sendSlots(p[1],s));
    uint8_t wire[518];
    assert(read(p[0],wire,sizeof wire)==sizeof wire);
    assert(!memcmp(wire,(uint8_t[]){0x7e,6,1,2,0},5) && !memcmp(wire+5,s,512) && wire[517]==0xe7);
    close(p[0]); close(p[1]);
    Controller *c = [[Controller alloc] initWithAdapter:(OutputAdapter){mockOpen,mockSend,mockClose}];
    [c strobe]; assert(!opened && !c.connected);
    [c connect:@"fake"]; check(DARK,96,136,0);
    [c position:75 left:YES]; [c position:145 left:NO]; [c brightness:63]; [c blue]; check(BLUE,75,145,63);
    [c strobe]; check(FLASH,75,145,0);
    [c position:5 left:YES]; [c blue]; usleep(600000); [c strobe];
    check(DARK,75,145,0);
    [c strobe]; usleep(500000); check(FLASH,75,145,0);
    usleep(600000); check(DARK,75,145,0);
    [c strobe]; [c off]; check(DARK,75,145,0);
    [c strobe]; broken=true;
    for(int i=0;i<50 && c.connected;i++) usleep(10000);
    assert(!c.connected && closed==1 && opened==1);
    broken=false; [c connect:@"fake"]; check(DARK,75,145,0);
    [c disconnect]; assert(closed==2);
    puts("PASS: Paketbytes, Deadline, Doppelklick, UI-Pause, Positionen, Helligkeit, Blackout, USB-Fehler und dunkler Neustart.");
    return 0;
}}
