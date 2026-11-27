#import "DeskSession.h"
#import "ConnectStream.h"
#import <QuartzCore/QuartzCore.h>

static NSColor *color(unsigned rgb) {
    return [NSColor colorWithSRGBRed:(rgb>>16)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
static NSBezierPath *rounded(NSRect rect, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
}
static void gradient(NSBezierPath *path, NSColor *top, NSColor *bottom) {
    [[[NSGradient alloc] initWithStartingColor:top endingColor:bottom] drawInBezierPath:path angle:90];
}
static void paintImage(NSImage *image, NSRect area) {
    [image drawInRect:area fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
             fraction:1 respectFlipped:YES hints:nil];
}

@interface DeskSurface : NSView
@property (strong) NSImage *fabric;
@end
@implementation DeskSurface
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty { paintImage(self.fabric,self.bounds); }
@end

@interface LightPad : NSButton
@property (strong) NSImage *legend;
@property (strong) NSColor *accent;
@property (nonatomic) CGFloat heat;
- (void)setLit:(BOOL)lit;
@end
@implementation LightPad {
    BOOL _lit;
}
- (BOOL)isFlipped { return YES; }
+ (id)defaultAnimationForKey:(NSString *)key {
    if ([key isEqual:@"heat"]) return [CABasicAnimation animation];
    return [super defaultAnimationForKey:key];
}
- (void)setHeat:(CGFloat)heat { _heat=heat; self.needsDisplay=YES; }
- (void)setLit:(BOOL)lit {
    if (_lit==lit) return;
    _lit=lit;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration=lit?.08:.13;
        [[self animator] setHeat:lit?1:0];
    } completionHandler:nil];
}
- (void)drawRect:(NSRect)dirty {
    CGFloat heat=fmin(1,fmax(0,self.heat));
    NSRect face=NSInsetRect(self.bounds,9,10);
    NSRect well=NSOffsetRect(face,0,5);
    [color(0x0c0c10) setFill]; [rounded(NSInsetRect(well,-3,-3),22) fill];
    face=NSOffsetRect(face,0,self.highlighted?4:heat);
    NSBezierPath *key=rounded(face,19);
    [NSGraphicsContext saveGraphicsState];
    if (heat>0.01) {
        NSShadow *glow=[NSShadow new];
        glow.shadowColor=[self.accent colorWithAlphaComponent:.65*heat];
        glow.shadowBlurRadius=8; glow.shadowOffset=NSZeroSize; [glow set];
    }
    [color(0x3d3640) setFill]; [key fill];
    [NSGraphicsContext restoreGraphicsState];
    NSColor *top=[color(0x4d414a) blendedColorWithFraction:heat*.8 ofColor:self.accent];
    NSColor *bottom=[color(0x1b1720) blendedColorWithFraction:heat*.32 ofColor:self.accent];
    gradient(key,top,bottom);
    [[color(0x756670) blendedColorWithFraction:heat ofColor:self.accent] setStroke];
    key.lineWidth=1; [key stroke];
    paintImage(self.legend,NSMakeRect(NSMidX(face)-76,NSMidY(face)-48,152,96));
}
@end

enum { LeftSlider=10, RightSlider, MasterDial, SaveDefault, InfoKey };
@interface InfoButton : NSButton
@end
@implementation InfoButton
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSPoint center=NSMakePoint(NSMidX(self.bounds),NSMidY(self.bounds));
    NSRect face=NSMakeRect(center.x-13,center.y-13,26,26);
    NSBezierPath *rim=[NSBezierPath bezierPathWithOvalInRect:face];
    gradient(rim,color(0xa69884),color(0x554c48));
    gradient([NSBezierPath bezierPathWithOvalInRect:NSInsetRect(face,1.3,1.3)],
             color(self.highlighted?0x484047:0x38383e),color(0x212026));
    [color(0xffdfae) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x-1.5,center.y-5.8,3,3)] fill];
    [rounded(NSMakeRect(center.x-1.3,center.y-1.2,2.6,7),1.3) fill];
}
@end

@interface DeskSlider : NSSlider
@end
@implementation DeskSlider {
    CGFloat _startY;
    double _startValue;
}
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    CGFloat fraction=(self.doubleValue-self.minValue)/(self.maxValue-self.minValue);
    if (self.tag!=MasterDial) {
        CGFloat x=13+180*fraction;
        NSBezierPath *thumb=rounded(NSMakeRect(x-9,5,18,26),6);
        gradient(thumb,color(0xffdea0),color(0xaa601b));
        return;
    }
    NSPoint c=NSMakePoint(NSMidX(self.bounds),NSMidY(self.bounds));
    NSBezierPath *rim=[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(self.bounds,3,3)];
    gradient(rim,color(0x383640),color(0x101014));
    NSBezierPath *track=[NSBezierPath bezierPath];
    [track appendBezierPathWithArcWithCenter:c radius:78 startAngle:135 endAngle:405];
    track.lineWidth=9; track.lineCapStyle=NSLineCapStyleRound; [color(0x131217) setStroke]; [track stroke];
    if (fraction>0) {
        NSBezierPath *arc=[NSBezierPath bezierPath];
        [arc appendBezierPathWithArcWithCenter:c radius:78 startAngle:135 endAngle:135+270*fraction];
        arc.lineCapStyle=NSLineCapStyleRound;
        arc.lineWidth=11; [[color(0xee6718) colorWithAlphaComponent:.45] setStroke]; [arc stroke];
        arc.lineWidth=6; [color(0xffb32e) setStroke]; [arc stroke];
    }
    NSBezierPath *knob=[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(self.bounds,27,27)];
    gradient(knob,color(0x44434d),color(0x17161c));
    CGFloat angle=(135+270*fraction)*M_PI/180;
    NSBezierPath *index=[NSBezierPath bezierPath];
    [index moveToPoint:NSMakePoint(c.x+47*cos(angle),c.y+47*sin(angle))];
    [index lineToPoint:NSMakePoint(c.x+57*cos(angle),c.y+57*sin(angle))];
    index.lineWidth=3; index.lineCapStyle=NSLineCapStyleRound; [color(0xffc76b) setStroke]; [index stroke];
}
- (void)track:(NSEvent *)event {
    NSPoint p=[self convertPoint:event.locationInWindow fromView:nil];
    double value=self.tag==MasterDial ? _startValue+(_startY-p.y)*255/140 :
                 self.minValue+(p.x-13)/180*(self.maxValue-self.minValue);
    self.integerValue=lround(fmin(self.maxValue,fmax(self.minValue,value)));
    self.needsDisplay=YES;
    [self sendAction:self.action to:self.target];
}
- (void)mouseDown:(NSEvent *)event {
    if (!self.enabled) return;
    [self.window makeFirstResponder:self];
    _startY=[self convertPoint:event.locationInWindow fromView:nil].y;
    _startValue=self.doubleValue;
    if (self.tag!=MasterDial) [self track:event];
}
- (void)mouseDragged:(NSEvent *)event { if (self.enabled) [self track:event]; }
@end

@implementation DeskSession {
    Controller *_controller;
    void (^_ended)(void);
    NSImageView *_card;
    NSMutableArray<LightPad *> *_pads;
    DeskSlider *_left, *_right, *_master;
    NSButton *_save;
    ConnectStream *_stream;
    NSTimeInterval _offUntil;
}
- (DeskSlider *)slider:(NSString *)name tag:(NSInteger)tag frame:(NSRect)rect value:(int)value {
    DeskSlider *slider=[[DeskSlider alloc] initWithFrame:rect];
    slider.tag=tag; slider.minValue=tag==LeftSlider?LeftMinimum:0; slider.maxValue=255;
    slider.integerValue=value; slider.continuous=YES;
    slider.target=self; slider.action=@selector(adjust:);
    [slider setAccessibilityLabel:name];
    [_window.contentView addSubview:slider];
    return slider;
}
- (void)adjust:(DeskSlider *)sender {
    if (sender==_master) [_controller brightness:(uint8_t)sender.integerValue];
    else [_controller position:(uint8_t)(sender==_left?sender.integerValue:255-sender.integerValue) left:sender==_left];
    [self refresh];
}
- (void)press:(LightPad *)pad {
    [_controller playPad:(int)pad.tag];
    _offUntil=pad.tag==9?NSProcessInfo.processInfo.systemUptime+.18:0;
    [self refresh];
}
- (void)save:(id)sender { [_controller savePositions]; }
- (void)info:(id)sender {
    _card.hidden=!_card.hidden;
    _master.hidden=_left.hidden=_right.hidden=_save.hidden=!_card.hidden;
}
- (BOOL)start:(NSURL *)art controller:(Controller *)controller ended:(void (^)(void))ended error:(NSError **)error {
    NSArray *titles=@[@"Blaulicht",@"Geschenk 1 Coin",@"Geschenk 2–99 Coins",@"Geschenk 100+ Coins",
                      @"Special",@"Ankündigung",@"Finale",@"Strobo · 1 Sekunde",@"ALLES AUS"];
    const unsigned palette[]={0x309bff,0xff3341,0x2bd6a3,0xb06aff,0xff5bc7,0x39dce6,0xffbd39,0xa5c9ff,0xff413e};
    NSMutableDictionary *images=[NSMutableDictionary dictionary];
    NSMutableArray *names=[NSMutableArray arrayWithObjects:@"gewebe",@"info",nil];
    for (int i=1;i<=9;i++) [names addObject:[NSString stringWithFormat:@"pad%d",i]];
    for (NSString *name in names) {
        NSURL *url=[art URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"png"]];
        NSImage *image=url?[[NSImage alloc] initWithContentsOfURL:url]:nil;
        if (!image.isValid) {
            if (error) *error=[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError
                userInfo:@{NSLocalizedDescriptionKey:[NSString stringWithFormat:@"Pultgrafik %@ fehlt oder ist beschädigt.",name]}];
            return NO;
        }
        images[name]=image;
    }
    _controller=controller; _ended=[ended copy];
    _window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,920,532)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable
        backing:NSBackingStoreBuffered defer:NO];
    _window.title=@"IPS Lichtpult"; _window.releasedWhenClosed=NO; _window.delegate=self;
    DeskSurface *surface=[[DeskSurface alloc] initWithFrame:NSMakeRect(0,0,920,532)];
    surface.fabric=images[@"gewebe"]; _window.contentView=surface;
    _stream=[[ConnectStream alloc] initWithController:controller titles:titles];
    NSButton *connect=[NSButton buttonWithTitle:@"Connect Stream" target:_stream action:@selector(show)];
    connect.frame=NSMakeRect(744,26,138,32); [surface addSubview:connect];
    _pads=[NSMutableArray array];
    for (int i=0;i<9;i++) {
        LightPad *pad=[[LightPad alloc] initWithFrame:NSMakeRect(124+181*(i%3)-85,151+136*(i/3)-62,170,124)];
        pad.tag=i+1; pad.bordered=NO; pad.target=self; pad.action=@selector(press:);
        [pad sendActionOn:NSEventMaskLeftMouseDown];
        NSString *label=titles[i]; [pad setAccessibilityLabel:label]; pad.toolTip=label;
        pad.legend=images[[NSString stringWithFormat:@"pad%d",i+1]]; pad.accent=color(palette[i]);
        [surface addSubview:pad]; [_pads addObject:pad];
    }
    BarPositions pair=controller.positions;
    _master=[self slider:@"Gesamthelligkeit" tag:MasterDial frame:NSMakeRect(658,79,180,180) value:96];
    _left=[self slider:@"Leiste links" tag:LeftSlider frame:NSMakeRect(645,334,206,36) value:pair.left];
    _right=[self slider:@"Leiste rechts" tag:RightSlider frame:NSMakeRect(645,415,206,36) value:255-pair.right];
    _save=[NSButton buttonWithTitle:@"Default speichern" target:self action:@selector(save:)];
    _save.tag=SaveDefault; _save.frame=NSMakeRect(655,474,182,30); _save.transparent=YES;
    [surface addSubview:_save];
    InfoButton *info=[[InfoButton alloc] initWithFrame:NSMakeRect(851,472,38,40)];
    info.bordered=NO; info.target=self; info.action=@selector(info:); info.tag=InfoKey;
    [info setAccessibilityLabel:@"Produktinfo"]; info.toolTip=@"Produktinfo";
    [surface addSubview:info];
    _card=[NSImageView imageViewWithImage:images[@"info"]];
    _card.frame=NSMakeRect(607,95,292,368); _card.imageScaling=NSImageScaleProportionallyUpOrDown;
    _card.hidden=YES; [surface addSubview:_card];
    [_window center]; [self refresh];
    return YES;
}
- (void)refresh {
    int active=_controller.activePad;
    BOOL offPulse=NSProcessInfo.processInfo.systemUptime<_offUntil;
    for (LightPad *pad in _pads) [pad setLit:pad.tag==active || (offPulse && pad.tag==9)];
    _left.enabled=_right.enabled=active!=8;
}
- (void)windowWillClose:(NSNotification *)notification {
    [_stream stop];
    void (^ended)(void)=_ended; _ended=nil; _window.delegate=nil; _window=nil;
    if (ended) ended();
}
- (void)stop {
    [_stream stop]; _stream=nil;
    _ended=nil; _window.delegate=nil; [_window close]; _window=nil; _controller=nil;
}
@end
