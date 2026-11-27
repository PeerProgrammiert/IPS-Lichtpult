#import "Controller.h"
#import "StreamReceiver.h"
#include <assert.h>

static int testOpen(const char *p) { return 42; }
static int capture(int fd,const uint8_t *slots) { return 0; }
static void testClose(int fd) {}
static void tick(double duration) {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:duration]];
}
static void waitFor(BOOL (^ready)(void)) {
    NSDate *until=[NSDate dateWithTimeIntervalSinceNow:4];
    while (!ready() && until.timeIntervalSinceNow>0) tick(.005);
    assert(ready());
}
static int request(NSString *method,NSString *link) {
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:link]];
    req.HTTPMethod=method; req.timeoutInterval=1.5;
    if ([method isEqual:@"POST"]) {
        req.HTTPBody=[@"{\"event\":\"simulated gift\"}" dataUsingEncoding:NSUTF8StringEncoding];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    __block int status=-1;
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *res,NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{ status=error?0:(int)((NSHTTPURLResponse *)res).statusCode; });
    }] resume];
    waitFor(^BOOL{ return status>=0; });
    return status;
}
int main(void) { @autoreleasepool {
    Controller *c=[[Controller alloc] initWithAdapter:(OutputAdapter){testOpen,capture,testClose}];
    StreamReceiver *r=[[StreamReceiver alloc] initWithPort:0 token:NSUUID.UUID.UUIDString];
    assert(!r.ready);
    BOOL (^fire)(int)=^BOOL(int pad){ return [c triggerStreamPad:pad]; };
    [r start:fire]; waitFor(^BOOL{ return r.ready; });
    NSString *link=[r linkForPad:1];
    assert(request(@"POST",link)==503);
    [c connect:@"isolated"];
    assert(request(@"OPTIONS",link)==204 && c.activePad==0);
    assert(request(@"HEAD",link)==405 && c.activePad==0);
    assert(request(@"POST",[link stringByAppendingString:@"0"])==404);
    for (int i=1;i<=8;i++) {
        NSString *pad=[r linkForPad:i];
        assert(request(@"POST",pad)==204 && c.activePad==i);
        assert(request(@"GET",pad)==204 && c.activePad==i);
        assert(request(@"POST",[r linkForPad:9])==204 && c.activePad==0);
    }
    NSString *flash=[r linkForPad:8];
    assert(request(@"POST",flash)==204);
    tick(.55);
    assert(request(@"POST",flash)==204 && c.flashing);
    tick(.53); assert(!c.flashing);
    assert(request(@"POST",link)==204);
    [c playPad:1]; assert(c.activePad==0);
    [r stop]; tick(.1);
    assert(request(@"POST",link)==0 && c.activePad==0);
    [c disconnect];
    puts("PASS: local HTTP, 9 pad links, off/disconnected, repeats, manual toggle, strobe deadline, blackout");
}}
