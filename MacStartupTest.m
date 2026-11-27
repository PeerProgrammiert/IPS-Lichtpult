#define MINISPIDER_PANEL_TEST
#import "Panel.m"
#import "StreamReceiver.h"
#include <assert.h>
#include <fcntl.h>
#include <unistd.h>

// No IOKit enumeration or serial-port access; the owner check sees ordinary test files.
@interface FixturePanel : Panel
@property (copy) NSDictionary<NSString *, NSNumber *> *fixtures;
@end
@implementation FixturePanel
- (NSDictionary<NSString *, NSNumber *> *)availablePorts { return self.fixtures; }
@end

static unsigned opens;
static uint8_t firstFrame[512];
static BOOL received;
static int mockOpen(const char *path) { opens++; received = NO; return 19; }
static int mockSend(int fd, const uint8_t *slots) {
    assert(fd == 19);
    if (!received) { memcpy(firstFrame, slots, sizeof firstFrame); received = YES; }
    return 0;
}
static void mockClose(int fd) { assert(fd == 19); }

int main(int argc, char **argv) { @autoreleasepool {
    assert(argc == 2);
    NSString *directory = [NSString stringWithUTF8String:argv[1]];
    NSURL *home = [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES].URLByResolvingSymlinksInPath;
    NSURL *fixtureHome = [NSURL fileURLWithPath:directory isDirectory:YES].URLByResolvingSymlinksInPath;
    assert([home.path isEqual:fixtureHome.path]);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    assert([NSBundle.mainBundle.bundleIdentifier isEqual:@"de.ichpromptesongs.prototype.minispiderusb"]);
    assert([NSBundle.mainBundle URLForResource:@"Kurzanleitung" withExtension:@"pdf"]);
    NSURL *support = [[NSURL fileURLWithPath:directory isDirectory:YES] URLByAppendingPathComponent:@"Library/Application Support" isDirectory:YES];
    NSURL *settings = [[support URLByAppendingPathComponent:@"MiniSpider FX"] URLByAppendingPathComponent:@"Defaultposition.plist"];
    assert([settings.path hasPrefix:directory]);
    assert([NSFileManager.defaultManager createDirectoryAtURL:settings.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL]);
    assert([(@{@"left": @75, @"right": @163}) writeToURL:settings error:NULL]);
    NSString *token = @"94D85628-D5B4-480F-9BD4-B2F689A45237";
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{@"StreamLinkID": token} forName:NSArgumentDomain];

    assert(usbCandidate(USBEurolite51860122,0x0403,0x6001,"FT232R USB UART"));
    assert(usbCandidate(USBEnttec70304,0x0403,0x6001,"DMX USB PRO"));
    assert(usbCandidate(USBEnttec70304,0x0403,0x6001,"USB Serial Port"));
    assert(!usbCandidate(USBEurolite51860122,0x0403,0x6001,"DMX USB PRO"));
    assert(!usbCandidate(USBEnttec70304,0x0403,0x6001,"DMX USB PRO Mk2"));
    assert(!usbCandidate(USBEnttec70304,0x0403,0x6001,"Open DMX USB"));
    assert(!usbCandidate(USBEnttec70304,0x0403,0x6001,"GPS"));
    assert(!usbCandidate(USBEnttec70304,0x0403,0x6010,"DMX USB PRO"));
    assert(!usbCandidate(USBEnttec70304,0x1234,0x6001,"FT232R USB UART"));
    FixturePanel *panel = [[FixturePanel alloc] initWithAdapter:(OutputAdapter){mockOpen, mockSend, mockClose}];
    panel.fixtures = @{};
    [panel applicationDidFinishLaunching:[NSNotification notificationWithName:NSApplicationDidFinishLaunchingNotification object:NSApp]];
    NSButton *connect = [panel valueForKey:@"_connect"];
    NSTextField *status = [panel valueForKey:@"status"];
    NSPopUpButton *port = [panel valueForKey:@"port"];
    assert([connect.title isEqual:@"Lampe verbinden"] && connect.enabled);
    assert(!opens && ![panel valueForKey:@"desk"]);
    [connect performClick:nil];
    assert(!opens && [status.stringValue containsString:@"Interface per USB"]);
    NSString *cable = [directory stringByAppendingPathComponent:@"test-cable"];
    NSString *other = [directory stringByAppendingPathComponent:@"second-cable"];
    int held = open(cable.fileSystemRepresentation, O_CREAT | O_RDWR, 0600);
    assert(held >= 0);
    panel.fixtures = @{cable: @(USBGenericFTDI), other: @(USBGenericFTDI)};
    [connect performClick:nil];
    assert(!opens && [status.stringValue containsString:@"Anschluss"]);
    [port selectItemWithTitle:cable.lastPathComponent];
    [connect performClick:nil];
    assert(!opens && [status.stringValue containsString:@"belegt"]);
    close(held);
    [connect performClick:nil];
    assert(opens == 1 && [panel valueForKey:@"desk"]);
    uint8_t expected[512] = {0};
    expected[0] = 75; expected[2] = 163;
    assert(received && !memcmp(firstFrame, expected, sizeof expected));
    assert([connect.title isEqual:@"Trennen"]);
    id stream = [[panel valueForKey:@"desk"] valueForKey:@"stream"];
    StreamReceiver *receiver = [stream valueForKey:@"receiver"];
    assert([[receiver linkForPad:1] containsString:token] && !receiver.ready);
    assert([[NSUserDefaults.standardUserDefaults stringForKey:@"StreamLinkID"] isEqual:token]);
    [connect performClick:nil];
    assert(![panel valueForKey:@"desk"] && [connect.title isEqual:@"Lampe verbinden"]);
    NSPopUpButton *model = [panel valueForKey:@"model"];
    panel.fixtures = @{cable: @(USBGenericFTDI)};
    [panel refreshPorts];
    assert(panel.selectedModel == USBEurolite51860122 && [port.selectedItem.representedObject isEqual:cable]);
    assert([status.stringValue containsString:@"Modell am Gerät prüfen"]);
    panel.fixtures = @{cable: @(USBReportedModel)};
    [model selectItemAtIndex:1];
    [model sendAction:model.action to:model.target];
    assert(panel.selectedModel == USBEnttec70304 && !port.selectedItem.representedObject);
    [connect performClick:nil];
    assert(opens == 1);
    [port selectItemAtIndex:1];
    [panel selectedPort:nil];
    assert([status.stringValue containsString:@"USB-Modellname erkannt"]);
    [connect performClick:nil];
    assert(opens == 2 && [panel valueForKey:@"desk"] && !model.enabled);
    assert(received && !memcmp(firstFrame,expected,sizeof expected));
    [connect performClick:nil];
    assert(![panel valueForKey:@"desk"] && model.enabled);
    puts("PASS: ENTTEC and Eurolite profile filters, single-port selection and manual dark connection");
    puts("PASS: cold launch without output, missing/multiple/busy cable, dark manual connect, legacy position and link ID, manual disconnect");
}}
