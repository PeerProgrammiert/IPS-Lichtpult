#import "ConnectStream.h"
#import "StreamReceiver.h"
#import "TikFinityPreview.h"

@implementation ConnectStream {
    Controller *_controller;
    StreamReceiver *_receiver;
    TikFinityPreview *_preview;
    NSButton *_previewToggle;
    NSPopUpButton *_field;
    NSTextField *_previewStatus;
    NSPanel *_window;
    NSButton *_toggle;
    NSTextField *_status;
    NSArray<NSString *> *_titles;
}
- (instancetype)initWithController:(Controller *)controller titles:(NSArray<NSString *> *)titles {
    if ((self=[super init])) {
        _controller=controller; _titles=[titles copy];
        NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
        NSString *token=[defaults stringForKey:@"StreamLinkID"];
        if (![[NSUUID alloc] initWithUUIDString:token ?: @""]) {
            token=NSUUID.UUID.UUIDString;
            [defaults setObject:token forKey:@"StreamLinkID"];
        }
        _receiver=[[StreamReceiver alloc] initWithPort:35192 token:token];
        __weak ConnectStream *weak=self;
        _preview=[TikFinityPreview new];
        _preview.statusChanged=^(BOOL ready, NSString *message) {
            ConnectStream *s=weak;
            if (!s) return;
            s->_previewToggle.state=ready ? NSControlStateValueOn : NSControlStateValueOff;
            s->_previewStatus.stringValue=message;
        };
        _receiver.statusChanged=^(NSString *message) {
            ConnectStream *s=weak;
            if (s) {
                s->_status.stringValue=message;
                s->_toggle.state=s->_receiver.ready?NSControlStateValueOn:NSControlStateValueOff;
            }
        };
    }
    return self;
}
- (void)toggle:(NSButton *)sender {
    if (sender.state==NSControlStateValueOff) {
        [_receiver stop]; _status.stringValue=@"Empfang AUS";
    } else {
        _status.stringValue=@"Empfang startet …";
        __weak ConnectStream *weak=self;
        [_receiver start:^BOOL(int pad) {
            ConnectStream *s=weak;
            return s && [s->_controller triggerStreamPad:pad];
        }];
    }
}
- (void)togglePreview:(NSButton *)sender {
    if (sender.state==NSControlStateValueOff) {
        [_preview stop];
        _previewStatus.stringValue=@"Testempfang aus";
        return;
    }
    _previewStatus.stringValue=@"Testempfang startet …";
    __weak ConnectStream *weak=self;
    [_preview start:^BOOL {
        ConnectStream *s=weak;
        if (!s) return NO;
        NSInteger index=s->_field.indexOfSelectedItem;
        if (index<0 || index>=(NSInteger)s->_titles.count) return NO;
        BOOL accepted=[s->_controller triggerStreamPad:(int)index+1];
        s->_previewStatus.stringValue=accepted ? [@"Letzter Test · " stringByAppendingString:s->_titles[index]] : @"USB-Ausgang getrennt";
        return accepted;
    }];
}
- (void)copyLink:(NSButton *)sender {
    NSPasteboard *pasteboard=NSPasteboard.generalPasteboard;
    [pasteboard clearContents];
    [pasteboard setString:[_receiver linkForPad:(int)sender.tag] forType:NSPasteboardTypeString];
    _status.stringValue=[NSString stringWithFormat:@"Link kopiert · %@",_titles[sender.tag-1]];
}
- (void)show {
    if (!_window) {
        _window=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,420,540)
            styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
        _window.title=@"Connect Stream"; _window.releasedWhenClosed=NO;
        NSView *view=_window.contentView;
        _previewToggle=[NSButton checkboxWithTitle:@"TikFinity-Testempfang" target:self action:@selector(togglePreview:)];
        _previewToggle.frame=NSMakeRect(20,502,360,25); [view addSubview:_previewToggle];
        NSTextField *fieldLabel=[NSTextField labelWithString:@"Lichtfeld"];
        fieldLabel.frame=NSMakeRect(23,468,70,22); [view addSubview:fieldLabel];
        _field=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(94,465,300,29) pullsDown:NO];
        [_field addItemsWithTitles:_titles]; [_field selectItemAtIndex:1];
        [_field setAccessibilityLabel:@"Lichtfeld für TikFinity-Test"]; [view addSubview:_field];
        _previewStatus=[NSTextField labelWithString:@"Testempfang aus"];
        _previewStatus.frame=NSMakeRect(23,436,375,23); [view addSubview:_previewStatus];
        NSBox *divider=[[NSBox alloc] initWithFrame:NSMakeRect(20,417,378,1)];
        divider.boxType=NSBoxSeparator; [view addSubview:divider];
        _toggle=[NSButton checkboxWithTitle:@"Stream-Empfang (Webhook-Links)" target:self action:@selector(toggle:)];
        _toggle.frame=NSMakeRect(20,371,370,26); [view addSubview:_toggle];
        NSTextField *hint=[NSTextField labelWithString:@"Link in die Webhook-Aktion des Events einfügen."];
        hint.frame=NSMakeRect(20,339,355,24); [view addSubview:hint];
        for (int i=0;i<9;i++) {
            CGFloat y=306-i*33;
            NSTextField *name=[NSTextField labelWithString:[NSString stringWithFormat:@"%d   %@",i+1,_titles[i]]];
            name.frame=NSMakeRect(20,y,215,22); [view addSubview:name];
            NSButton *copy=[NSButton buttonWithTitle:@"Link kopieren" target:self action:@selector(copyLink:)];
            copy.tag=i+1; copy.frame=NSMakeRect(245,y-2,124,27);
            [copy setAccessibilityLabel:[@"Link kopieren · " stringByAppendingString:_titles[i]]]; [view addSubview:copy];
        }
        _status=[NSTextField labelWithString:@"Empfang AUS"];
        _status.textColor=NSColor.secondaryLabelColor; _status.frame=NSMakeRect(20,9,350,20); [view addSubview:_status];
        [_window center];
    }
    [_window makeKeyAndOrderFront:nil];
}
- (void)stop { [_preview stop]; [_receiver stop]; [_window close]; }
@end
