#import "StreamReceiver.h"
#import <Network/Network.h>
#import <CFNetwork/CFNetwork.h>

@implementation StreamReceiver {
    NSString *_prefix;
    uint16_t _port;
    nw_listener_t _listener;
    NSMutableSet *_peers;
    BOOL (^_trigger)(int);
}
- (instancetype)initWithPort:(uint16_t)port token:(NSString *)token {
    if ((self=[super init])) {
        _port=port;
        _prefix=[NSString stringWithFormat:@"/light/%@/",token];
        _peers=[NSMutableSet set];
    }
    return self;
}
- (NSString *)linkForPad:(int)pad {
    unsigned port=_port ?: (_ready ? nw_listener_get_port(_listener) : 0);
    return [NSString stringWithFormat:@"http://127.0.0.1:%u%@%d",port,_prefix,pad];
}
- (void)closePeer:(nw_connection_t)peer {
    [_peers removeObject:peer];
    nw_connection_cancel(peer);
}
- (void)finish:(nw_connection_t)peer status:(int)code {
    NSString *reason=@{@204:@"No Content",@400:@"Bad Request",@404:@"Not Found",@405:@"Method Not Allowed",
                       @413:@"Content Too Large",@503:@"Unavailable"}[@(code)];
    NSString *response=[NSString stringWithFormat:@"HTTP/1.1 %d %@\r\nConnection: close\r\nCache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type\r\nAccess-Control-Allow-Private-Network: true\r\n\r\n",code,reason];
    NSData *bytes=[response dataUsingEncoding:NSUTF8StringEncoding];
    dispatch_data_t payload=dispatch_data_create(bytes.bytes,bytes.length,dispatch_get_main_queue(),^{ (void)bytes; });
    nw_connection_send(peer,payload,NW_CONNECTION_FINAL_MESSAGE_CONTEXT,true,^(nw_error_t error){ [self closePeer:peer]; });
}
// Wait for a complete request so an interrupted POST cannot trigger a cue.
- (int)process:(NSData *)bytes {
    static const char separator[]="\r\n\r\n";
    NSRange end=[bytes rangeOfData:[NSData dataWithBytes:separator length:4] options:0 range:NSMakeRange(0,bytes.length)];
    if (end.location==NSNotFound) return bytes.length>16384?413:0;
    if (end.location>16384) return 413;
    CFHTTPMessageRef msg=CFHTTPMessageCreateEmpty(NULL,true);
    BOOL valid=CFHTTPMessageAppendBytes(msg,bytes.bytes,NSMaxRange(end)) && CFHTTPMessageIsHeaderComplete(msg);
    NSString *method=CFBridgingRelease(CFHTTPMessageCopyRequestMethod(msg));
    NSURL *url=CFBridgingRelease(CFHTTPMessageCopyRequestURL(msg));
    NSString *length=CFBridgingRelease(CFHTTPMessageCopyHeaderFieldValue(msg,CFSTR("Content-Length")));
    NSString *transfer=CFBridgingRelease(CFHTTPMessageCopyHeaderFieldValue(msg,CFSTR("Transfer-Encoding")));
    CFRelease(msg);
    if (!valid || transfer || (length && (![length length] || [length rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound))) return 400;
    if (length.longLongValue>131072) return 413;
    if (bytes.length-NSMaxRange(end)<(NSUInteger)length.longLongValue) return 0;
    NSString *path=url.path;
    if (![path hasPrefix:_prefix] || path.length!=_prefix.length+1) return 404;
    int pad=[path characterAtIndex:_prefix.length]-'0';
    if (pad<1 || pad>9) return 404;
    if ([method isEqual:@"OPTIONS"]) return 204;
    if (![method isEqual:@"POST"] && ![method isEqual:@"GET"]) return 405;
    return _ready && _trigger && _trigger(pad) ? 204 : 503;
}
- (void)read:(nw_connection_t)peer buffer:(NSMutableData *)buffer {
    nw_connection_receive(peer,1,8192,^(dispatch_data_t data,nw_content_context_t context,bool complete,nw_error_t error) {
        if (![self->_peers containsObject:peer]) return;
        if (error) { [self closePeer:peer]; return; }
        if (data) dispatch_data_apply(data,^bool(dispatch_data_t region,size_t offset,const void *ptr,size_t count) {
            [buffer appendBytes:ptr length:count]; return true;
        });
        int code=[self process:buffer];
        if (code) [self finish:peer status:code];
        else if (complete) [self closePeer:peer];
        else [self read:peer buffer:buffer];
    });
}
- (void)start:(BOOL (^)(int))trigger {
    if (_listener) return;
    nw_parameters_t params=nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL,NW_PARAMETERS_DEFAULT_CONFIGURATION);
    NSString *port=[NSString stringWithFormat:@"%u",_port];
    nw_parameters_set_local_endpoint(params,nw_endpoint_create_host("127.0.0.1",port.UTF8String));
    nw_listener_t listener=nw_listener_create(params);
    if (!listener) { if (self.statusChanged) self.statusChanged(@"Empfang konnte nicht starten."); return; }
    _listener=listener; _trigger=[trigger copy];
    nw_listener_set_queue(listener,dispatch_get_main_queue());
    nw_listener_set_state_changed_handler(listener,^(nw_listener_state_t state,nw_error_t error){
        if (self->_listener!=listener) return;
        if (state==nw_listener_state_ready) {
            self->_ready=YES;
            if (self.statusChanged) self.statusChanged(@"Empfang AN");
        } else if (state==nw_listener_state_failed || state==nw_listener_state_waiting) {
            [self stop];
            if (self.statusChanged) self.statusChanged(@"Empfang AUS · Lokaler Anschluss nicht verfügbar.");
        }
    });
    nw_listener_set_new_connection_handler(listener,^(nw_connection_t peer){
        if (self->_listener!=listener || !self->_ready || self->_peers.count>=32) { nw_connection_cancel(peer); return; }
        [self->_peers addObject:peer];
        nw_connection_set_queue(peer,dispatch_get_main_queue());
        nw_connection_start(peer);
        [self read:peer buffer:[NSMutableData data]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            if ([self->_peers containsObject:peer]) [self closePeer:peer];
        });
    });
    nw_listener_start(listener);
}
- (void)stop {
    _ready=NO; _trigger=nil;
    if (_listener) {
        nw_listener_cancel(_listener);
        _listener=nil;
    }
    for (nw_connection_t peer in _peers.allObjects) [self closePeer:peer];
}
@end
