#import <Cocoa/Cocoa.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/serial/IOSerialKeys.h>
#import "Controller.h"
#import "USBProfiles.h"
#import "DeskSession.h"

// Inspect metadata on the USB device itself. A hub's descriptor must never
// identify an attached serial device whose own product name is missing.
static USBMatch matchDevice(io_registry_entry_t serial, USBProfile profile) {
    io_registry_entry_t node = serial;
    IOObjectRetain(node);
    while (node) {
        if (IOObjectConformsTo(node, "IOUSBHostDevice") || IOObjectConformsTo(node, "IOUSBDevice")) {
            NSNumber *vid = CFBridgingRelease(IORegistryEntryCreateCFProperty(node,CFSTR("idVendor"),NULL,0));
            NSNumber *pid = CFBridgingRelease(IORegistryEntryCreateCFProperty(node,CFSTR("idProduct"),NULL,0));
            NSString *name = CFBridgingRelease(IORegistryEntryCreateCFProperty(node,CFSTR("USB Product Name"),NULL,0));
            IOObjectRelease(node);
            return usbCandidate(profile,vid.unsignedIntValue,pid.unsignedIntValue,name.UTF8String);
        }
        io_registry_entry_t parent = IO_OBJECT_NULL;
        kern_return_t result = IORegistryEntryGetParentEntry(node,kIOServicePlane,&parent);
        IOObjectRelease(node);
        if (result != KERN_SUCCESS) break;
        node = parent;
    }
    return USBExcluded;
}
static NSDictionary<NSString *, NSNumber *> *ports(USBProfile profile) {
    NSMutableDictionary *paths = [NSMutableDictionary dictionary];
    io_iterator_t devices;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOSerialBSDServiceValue), &devices)) return paths;
    io_object_t service;
    while ((service = IOIteratorNext(devices))) {
        NSString *path = CFBridgingRelease(IORegistryEntryCreateCFProperty(service, CFSTR(kIOCalloutDeviceKey), NULL, 0));
        USBMatch match = matchDevice(service,profile);
        if (path && match != USBExcluded) paths[path] = @(match);
        IOObjectRelease(service);
    }
    IOObjectRelease(devices);
    return paths;
}
@interface Panel : NSObject <NSApplicationDelegate, NSWindowDelegate>
- (instancetype)initWithAdapter:(OutputAdapter)adapter;
- (instancetype)initWithAdapter:(OutputAdapter)adapter profileURL:(NSURL *)profileURL;
@end
@implementation Panel {
    Controller *_controller;
    OutputAdapter _adapter;
    NSString *_connectionHint;
    NSWindow *_window;
    NSPopUpButton *_port, *_model;
    NSButton *_connect, *_rescan, *_blue, *_flash, *_off;
    NSSlider *_left, *_right, *_level;
    NSMapTable<NSSlider *, NSTextField *> *_readouts;
    NSURL *_profileURL;
    NSTextField *_saveStatus;
    NSTextField *_status;
    NSStackView *_stack;
    NSURL *_deskProject;
    DeskSession *_desk;
    NSPopover *_info;
}
- (instancetype)initWithAdapter:(OutputAdapter)adapter {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *profile = [[support URLByAppendingPathComponent:@"MiniSpider FX" isDirectory:YES]
                      URLByAppendingPathComponent:@"Defaultposition.plist"];
    return [self initWithAdapter:adapter profileURL:profile];
}
- (instancetype)initWithAdapter:(OutputAdapter)adapter profileURL:(NSURL *)profileURL {
    if ((self = [super init])) {
        _adapter = adapter;
        _profileURL = profileURL;
        _controller = [[Controller alloc] initWithAdapter:adapter profileURL:_profileURL];
        _readouts = [NSMapTable strongToStrongObjectsMapTable];
    }
    return self;
}
- (USBProfile)selectedModel {
    return _model.indexOfSelectedItem == 1 ? USBEnttec70304 : USBEurolite51860122;
}
- (NSDictionary<NSString *, NSNumber *> *)availablePorts { return ports(self.selectedModel); }
- (void)changedModel:(id)sender {
    [_port removeAllItems];
    [self refreshPorts];
}
- (void)refreshPorts {
    NSString *selected = _port.selectedItem.representedObject;
    NSDictionary<NSString *, NSNumber *> *models = [self availablePorts];
    NSArray<NSString *> *found = [models.allKeys sortedArrayUsingSelector:@selector(compare:)];
    [_port removeAllItems];
    if (found.count != 1 || self.selectedModel == USBEnttec70304)
        [_port addItemWithTitle:found.count ? @"Anschluss auswählen …" : @"Kein Anschluss gefunden"];
    for (NSString *path in found) {
        [_port addItemWithTitle:path.lastPathComponent];
        _port.lastItem.representedObject = path;
        _port.lastItem.tag = models[path].integerValue;
        if ([selected isEqual:path]) [_port selectItem:_port.lastItem];
    }
    [self selectedPort:nil];
}
- (void)selectedPort:(id)sender {
    if (_port.selectedItem.representedObject) {
        _connectionHint = _port.selectedItem.tag == USBReportedModel ? @"USB-Modellname erkannt."
            : @"FTDI-Anschluss · Modell am Gerät prüfen.";
    } else if (_port.numberOfItems > 1) {
        _connectionHint = @"Den Anschluss des gewählten Modells auswählen. Bei generischen FTDI-Geräten hilft ein Vergleich vor und nach dem Einstecken.";
    } else {
        _connectionHint = @"Interface per USB anschließen und „Neu suchen“ wählen.";
    }
    [self update];
}
- (void)openGuide:(id)sender {
    NSURL *guide = [NSBundle.mainBundle URLForResource:@"Kurzanleitung" withExtension:@"pdf"];
    if (!guide || ![NSWorkspace.sharedWorkspace openURL:guide]) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Die Kurzanleitung konnte nicht geöffnet werden.";
        alert.informativeText = @"Bitte IPS Lichtpult mit dem Installationspaket erneut installieren.";
        [alert runModal];
    }
}
- (NSButton *)button:(NSString *)title action:(SEL)action {
    return [NSButton buttonWithTitle:title target:self action:action];
}
- (void)row:(NSArray *)controls {
    NSStackView *row = [NSStackView stackViewWithViews:controls];
    row.spacing = 12;
    [_stack addArrangedSubview:row];
}
- (NSSlider *)slider:(NSString *)label initial:(int)value {
    NSSlider *slider = [NSSlider sliderWithValue:value minValue:0 maxValue:255 target:self action:@selector(adjust:)];
    [slider.widthAnchor constraintEqualToConstant:230].active = YES;
    slider.continuous = YES;
    NSTextField *name = [NSTextField labelWithString:label];
    [name.widthAnchor constraintEqualToConstant:125].active = YES;
    NSTextField *number = [NSTextField labelWithString:@""];
    [number.widthAnchor constraintEqualToConstant:38].active = YES;
    number.integerValue = value;
    [_readouts setObject:number forKey:slider];
    [self row:@[name, slider, number]];
    return slider;
}
- (void)showInfo:(NSButton *)button {
    if (_info.shown) { [_info close]; return; }
    if (!_info) {
        NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        NSString *details = [NSString stringWithFormat:
            @"IPS Lichtpult · Version %@\n\nUnterstützte Interfaces\nEurolite USB-DMX512 PRO Cable Interface (51860122)\nENTTEC DMX USB PRO (70304, experimentell)\n\nKontakt\npeer@ichpromptesongs.de\n\nWebsite\nwww.ichpromptesongs.de/tools\n\nPeer Breier · IchPrompteSongs", version];
        NSTextField *label = [NSTextField labelWithString:details];
        label.selectable = YES;
        [label sizeToFit];
        NSSize size = label.frame.size;
        NSViewController *content = [NSViewController new];
        content.view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,size.width+36,size.height+36)];
        label.frameOrigin = NSMakePoint(18,18);
        [content.view addSubview:label];
        _info = [NSPopover new];
        _info.behavior = NSPopoverBehaviorTransient;
        _info.contentViewController = content;
    }
    [_info showRelativeToRect:button.bounds ofView:button preferredEdge:NSRectEdgeMaxY];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,560,445)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable
        backing:NSBackingStoreBuffered defer:NO];
    _deskProject=[NSBundle.mainBundle URLForResource:@"lichtpult" withExtension:nil];
    _window.title = @"IPS Lichtpult";
    _window.releasedWhenClosed = NO;
    _window.delegate = self;
    _stack = [NSStackView new];
    _stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _stack.alignment = NSLayoutAttributeLeading;
    _stack.spacing = 14;
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [_window.contentView addSubview:_stack];
    [_stack.leadingAnchor constraintEqualToAnchor:_window.contentView.leadingAnchor constant:24].active = YES;
    [_stack.topAnchor constraintEqualToAnchor:_window.contentView.topAnchor constant:22].active = YES;
    NSTextField *title = [NSTextField labelWithString:@"IPS Lichtpult"];
    title.font = [NSFont boldSystemFontOfSize:25];
    NSTextField *byline = [NSTextField labelWithString:@"Peer Breier · IchPrompteSongs"];
    byline.font = [NSFont systemFontOfSize:12];
    NSStackView *brand = [NSStackView stackViewWithViews:@[title, byline]];
    brand.orientation = NSUserInterfaceLayoutOrientationVertical;
    brand.alignment = NSLayoutAttributeLeading;
    brand.spacing = 1;
    [_stack addArrangedSubview:brand];
    [_stack addArrangedSubview:[NSTextField labelWithString:@"Lampe auf A001 und 17-Kanal-Modus stellen."]];
    _model = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_model addItemsWithTitles:@[@"Eurolite 51860122", @"ENTTEC DMX USB PRO 70304 (experimentell)"]];
    _model.target = self;
    _model.action = @selector(changedModel:);
    [_model setAccessibilityLabel:@"Interface-Modell"];
    [self row:@[[NSTextField labelWithString:@"Interface-Modell"], _model]];
    _port = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _port.target = self;
    _port.action = @selector(selectedPort:);
    _rescan = [self button:@"Neu suchen" action:@selector(refreshPorts)];
    _connect = [self button:@"Lampe verbinden" action:@selector(connect)];
    [self row:@[_port, _rescan, _connect]];
    if (_deskProject) {
        [_stack addArrangedSubview:[NSTextField labelWithString:@"Beim Verbinden fährt die Lampe dunkel auf ihre Startposition."]];
        [self row:@[[self button:@"Kurzanleitung" action:@selector(openGuide:)]]];
    } else {
    BarPositions pair = _controller.positions;
    _left = [self slider:@"Leiste links" initial:pair.left];
    _left.minValue = LeftMinimum;
    _right = [self slider:@"Leiste rechts" initial:pair.right];
    _right.integerValue = 255-pair.right;
    _level = [self slider:@"Helligkeit" initial:96];
    _blue = [self button:@"Licht an · Blau" action:@selector(light)];
    _flash = [self button:[NSString stringWithFormat:@"STROBO · %d s", StrobeSeconds] action:@selector(flash)];
    _off = [self button:@"ALLES AUS" action:@selector(off)];
    [self row:@[_blue, _flash, _off, [self button:@"Default speichern" action:@selector(saveDefault)]]];
    }
    _status = [NSTextField wrappingLabelWithString:@""];
    [_status.widthAnchor constraintEqualToConstant:510].active = YES;
    [_stack addArrangedSubview:_status];
    _saveStatus = [NSTextField labelWithString:@""];
    [_stack addArrangedSubview:_saveStatus];
    NSButton *infoButton = [self button:@"" action:@selector(showInfo:)];
    infoButton.image = [NSImage imageWithSystemSymbolName:@"info.circle" accessibilityDescription:@"Produktinfo"];
    infoButton.imagePosition = NSImageOnly;
    infoButton.bordered = NO;
    infoButton.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightMedium];
    infoButton.toolTip = @"Produktinfo";
    [infoButton setAccessibilityLabel:@"Produktinfo"];
    infoButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_window.contentView addSubview:infoButton];
    [infoButton.trailingAnchor constraintEqualToAnchor:_window.contentView.trailingAnchor constant:-16].active = YES;
    [infoButton.bottomAnchor constraintEqualToAnchor:_window.contentView.bottomAnchor constant:-12].active = YES;
    [self refreshPorts];
    [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *timer){ [self update]; }];
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(sleep:) name:NSWorkspaceWillSleepNotification object:nil];
    [_window center];
    [_window makeKeyAndOrderFront:nil];
    NSMenu *menu = [NSMenu new];
    NSMenu *application = [NSMenu new];
    NSMenuItem *appItem = [menu addItemWithTitle:@"IPS Lichtpult" action:NULL keyEquivalent:@""];
    appItem.submenu = application;
    [application addItemWithTitle:@"IPS Lichtpult beenden" action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenu *help = [[NSMenu alloc] initWithTitle:@"Hilfe"];
    NSMenuItem *helpItem = [menu addItemWithTitle:@"Hilfe" action:NULL keyEquivalent:@""];
    helpItem.submenu = help;
    [help addItemWithTitle:@"Kurzanleitung öffnen" action:@selector(openGuide:) keyEquivalent:@""].target = self;
    NSApp.mainMenu = menu;
}
- (void)update {
    if (_desk && !_controller.connected) [self stopDesk];
    [_desk refresh];
    BOOL connected = _controller.connected, flashing = _controller.flashing;
    _status.stringValue = _connectionHint ?: _controller.status;
    _saveStatus.stringValue = _controller.saveNotice;
    _connect.title = connected ? @"Trennen" : @"Lampe verbinden";
    _connect.enabled = YES;
    _model.enabled = _port.enabled = _rescan.enabled = !connected;
    _flash.enabled = connected;
    _blue.enabled = _left.enabled = _right.enabled = _level.enabled = connected && !flashing;
    _off.enabled = connected;
}
- (void)connect {
    if (_controller.connected) [self stopDesk];
    else {
        NSString *previous = _port.selectedItem.representedObject;
        [self refreshPorts];
        NSString *path = _port.selectedItem.representedObject;
        if (!path) return;
        if (![previous isEqual:path]) {
            _connectionHint = @"Die Kabelauswahl hat sich geändert. Anschluss prüfen und erneut verbinden.";
            [self update];
            return;
        }
        // TIOCEXCL prevents later opens; check both aliases for earlier users.
        NSString *tty = [path stringByReplacingOccurrencesOfString:@"/dev/cu." withString:@"/dev/tty."];
        if (![NSFileManager.defaultManager fileExistsAtPath:path] || ![NSFileManager.defaultManager fileExistsAtPath:tty]) {
            [self refreshPorts];
            _connectionHint = @"Kabelanschluss nicht verfügbar. Kabel neu einstecken und erneut verbinden.";
            [self update];
            return;
        }
        NSTask *owners = [NSTask new];
        owners.executableURL = [NSURL fileURLWithPath:@"/usr/sbin/lsof"];
        owners.arguments = @[@"-nP", @"-t", path, tty];
        NSPipe *output = [NSPipe pipe];
        owners.standardOutput = output;
        owners.standardError = [NSFileHandle fileHandleWithNullDevice];
        BOOL checked = [owners launchAndReturnError:NULL];
        NSData *pids = checked ? [output.fileHandleForReading readDataToEndOfFile] : nil;
        if (checked) [owners waitUntilExit];
        if (pids.length || !checked || owners.terminationStatus != 1) {
            _connectionHint = pids.length ? @"Kabel belegt. In QLC+ oder der anderen App freigeben und erneut verbinden."
                                          : @"Kabel konnte nicht geprüft werden. Kabel neu einstecken und erneut verbinden.";
            [self update];
            return;
        }
        _connectionHint = nil;
        if (_deskProject) {
            // Reopen dark with the last explicitly saved pair.
            _controller=[[Controller alloc] initWithAdapter:_adapter profileURL:_profileURL];
        }
        [_controller connect:path];
        if (_deskProject && _controller.connected) {
            _desk=[DeskSession new];
            NSError *error=nil;
            __weak Panel *weak=self;
            if (![_desk start:_deskProject controller:_controller ended:^{ [weak stopDesk]; } error:&error]) {
                [self stopDesk];
                NSAlert *alert=[NSAlert alertWithError:error]; [alert runModal];
            } else {
                [_desk.window makeKeyAndOrderFront:nil];
            }
        }
    }
    [self update];
}
- (void)adjust:(NSSlider *)slider {
    NSInteger value = lround(slider.doubleValue);
    slider.integerValue = value;
    if (slider == _right) value = 255-value;
    [_readouts objectForKey:slider].integerValue = value;
    if (slider == _level) [_controller brightness:(uint8_t)value];
    else if (slider == _left || slider == _right)
        [_controller position:(uint8_t)value left:slider == _left];
}
- (void)saveDefault { [_controller savePositions]; [self update]; }
- (void)light { [_controller blue]; [self update]; }
- (void)flash { [_controller strobe]; [self update]; }
- (void)off { [_controller off]; [self update]; }
- (void)stopDesk { [_desk stop]; _desk=nil; [_controller disconnect]; }
- (void)sleep:(NSNotification *)n { [self stopDesk]; }
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }
- (void)applicationWillTerminate:(NSNotification *)n { [self stopDesk]; }
@end
#ifndef MINISPIDER_PANEL_TEST
int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc == 2 && !strcmp(argv[1],"--list")) {
            NSMutableOrderedSet *paths = [NSMutableOrderedSet orderedSetWithArray:ports(USBEurolite51860122).allKeys];
            [paths addObjectsFromArray:ports(USBEnttec70304).allKeys];
            for (NSString *path in [paths.array sortedArrayUsingSelector:@selector(compare:)]) puts(path.fileSystemRepresentation);
            return 0;
        }
        NSApplication *app = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) Panel *delegate = [[Panel alloc] initWithAdapter:DMXProOutput];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app run];
        (void)delegate;
    }
}
#endif
