#import "ConnectStream.h"
#include <assert.h>
#include <stdatomic.h>

// Only memory receives DMX. The optional interactive run takes two real TikFinity previews.
static atomic_int red, blue;
static int openTest(const char *path) { return 42; }
static int capture(int fd,const uint8_t *s) {
    if (s[5] && s[7] && s[11]) atomic_fetch_add(&red,1);
    if (s[5] && s[9] && s[13]) atomic_fetch_add(&blue,1);
    return 0;
}
static void closeTest(int fd) {}
static void tick(void) { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]]; }
static void waitFor(BOOL (^condition)(void), int seconds) {
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!condition() && end.timeIntervalSinceNow>0) tick();
    assert(condition());
}
static NSDictionary *sendRequest(NSURLSessionWebSocketTask *socket, NSDictionary *args) {
    NSDictionary *req=@{@"request":@"DoAction",@"id":NSUUID.UUID.UUIDString,
                        @"action":@{@"name":@"IPS · Geschenk übertragen"},@"args":args};
    NSData *json=[NSJSONSerialization dataWithJSONObject:req options:0 error:NULL];
    NSString *text=[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    [socket sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:text] completionHandler:^(NSError *e){assert(!e);}];
    __block NSDictionary *reply=nil;
    [socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *msg,NSError *error){
        assert(!error);
        NSDictionary *received=[NSJSONSerialization JSONObjectWithData:[msg.string dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        dispatch_async(dispatch_get_main_queue(),^{ reply=received; });
    }];
    waitFor(^BOOL{return reply!=nil;},4);
    return reply;
}
int main(int argc,char **argv) { @autoreleasepool {
    BOOL interactive=argc==2 && !strcmp(argv[1],"--tikfinity");
    setbuf(stdout,NULL);
    [NSApplication sharedApplication];
    Controller *controller=[[Controller alloc] initWithAdapter:(OutputAdapter){openTest,capture,closeTest}];
    [controller connect:@"memory"];
    NSArray *titles=@[@"Blau",@"Rot",@"Multi",@"Sweep",@"Special",@"Ankündigung",@"Finale",@"Strobo",@"Aus"];
    ConnectStream *panel=[[ConnectStream alloc] initWithController:controller titles:titles];
    [panel show];
    NSWindow *window=nil;
    for (NSWindow *candidate in NSApp.windows) if ([candidate.title isEqual:@"Connect Stream"]) window=candidate;
    [window orderOut:nil];
    NSButton *toggle=nil;
    NSPopUpButton *picker=nil;
    NSTextField *status=nil;
    for (NSView *view in window.contentView.subviews) {
        if ([view isKindOfClass:NSPopUpButton.class]) picker=(NSPopUpButton *)view;
        if ([view isKindOfClass:NSButton.class] && [[(NSButton *)view title] isEqual:@"TikFinity-Testempfang"]) toggle=(NSButton *)view;
        if ([view isKindOfClass:NSTextField.class] && [[(NSTextField *)view stringValue] isEqual:@"Testempfang aus"]) status=(NSTextField *)view;
    }
    assert(toggle && !toggle.state && picker.numberOfItems==9 && picker.indexOfSelectedItem==1 && status);
    [toggle performClick:nil];
    waitFor(^BOOL{return [status.stringValue containsString:@"Bereit"];},4);
    NSURLSessionWebSocketTask *socket=nil;
    NSDictionary *manual=@{@"username":@"offline",@"tikfinityUsername":@"offline"};
    if (!interactive) {
        NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"ws://127.0.0.1:8180/"]];
        [request setValue:@"https://tikfinity.com" forHTTPHeaderField:@"Origin"];
        socket=[NSURLSession.sharedSession webSocketTaskWithRequest:request];
        [socket resume];
        NSMutableDictionary *gift=[manual mutableCopy]; gift[@"coins"]=@1;
        assert([sendRequest(socket,gift)[@"status"] isEqual:@"error"] && !controller.activePad);
        assert([sendRequest(socket,manual)[@"status"] isEqual:@"ok"]);
    }
    puts("Warten auf Vorschau 1 · Rot");
    waitFor(^BOOL{return atomic_load(&red)>0;},interactive?120:4);
    [picker selectItemAtIndex:0];
    assert(!atomic_load(&blue));
    puts("Vorschau 1 empfangen · Feld auf Blau gewechselt");
    if (!interactive) assert([sendRequest(socket,manual)[@"status"] isEqual:@"ok"]);
    waitFor(^BOOL{return atomic_load(&blue)>0;},interactive?120:4);
    assert([status.stringValue containsString:@"Blau"]);
    puts("Vorschau 2 empfangen · Blau");
    if (!interactive) {
        for (int field=3; field<=9; field++) {
            [picker selectItemAtIndex:field-1];
            assert([sendRequest(socket,manual)[@"status"] isEqual:@"ok"]);
            assert(controller.activePad==(field==9 ? 0 : field));
        }
    }
    [toggle performClick:nil];
    assert(!toggle.state && [status.stringValue isEqual:@"Testempfang aus"]);
    [socket cancel]; [panel stop]; [controller disconnect];
    puts("PASS: Feldwechsel in derselben Testsitzung, Ausgang nur im Speicher.");
}}
