#import "TikFinityPreview.h"
#import <Network/Network.h>

static NSString *const ActionID = @"0ed98eac-8b32-4b85-bbb2-9d4ce2e3ce82";
static NSString *const ActionName = @"IPS · Geschenk übertragen";

static BOOL matchesPreview(NSDictionary *request) {
    NSDictionary *action = request[@"action"];
    NSDictionary *args = request[@"args"];
    if (![action isKindOfClass:NSDictionary.class] || ![args isKindOfClass:NSDictionary.class]) return NO;
    NSString *identifier = action[@"id"], *name = action[@"name"];
    if ((!identifier && !name) || (identifier && ![ActionID isEqual:identifier]) ||
        (name && ![ActionName isEqual:name])) return NO;
    // The preview carries account fields. Simulated and real gifts carry additional event fields.
    NSArray *allowed = @[@"username",@"nickname",@"userId",@"profilePicturUrl",@"profilePictureUrl",
                         @"tikfinityUserId",@"tikfinityUsername"];
    return args[@"username"] && args[@"tikfinityUsername"] &&
        [[NSSet setWithArray:args.allKeys] isSubsetOfSet:[NSSet setWithArray:allowed]];
}

@implementation TikFinityPreview {
    nw_listener_t _listener;
    NSMutableSet *_clients;
    BOOL (^_preview)(void);
}
- (NSDictionary *)reply:(id)message {
    if (![message isKindOfClass:NSDictionary.class] || ![message[@"id"] isKindOfClass:NSString.class])
        return @{@"status":@"error",@"error":@"INVALID_REQUEST"};
    NSMutableDictionary *reply = [@{@"status":@"ok",@"id":message[@"id"]} mutableCopy];
    id request = message[@"request"];
    NSDictionary *events = @{@"General":@[@"Custom"]};
    if ([@"GetInfo" isEqual:request]) {
        reply[@"info"] = @{@"name":@"IPS Lichtpult",@"os":@"macOS",@"version":
                           [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.2"};
    } else if ([@"GetActions" isEqual:request]) {
        reply[@"actions"] = @[@{@"id":ActionID,@"name":ActionName,@"enabled":@YES,@"group":@"IPS",
                                @"subaction_count":@1,@"trigger_count":@1}];
        reply[@"count"] = @1;
    } else if ([@"GetEvents" isEqual:request] ||
               ([@"Subscribe" isEqual:request] && [events isEqual:message[@"events"]])) {
        reply[@"events"] = events;
    } else if (!([@"DoAction" isEqual:request] && matchesPreview(message) && _preview && _preview())) {
        reply[@"status"] = @"error";
        reply[@"error"] = @"NOT_ACCEPTED";
    }
    return reply;
}
- (void)drop:(nw_connection_t)client {
    [_clients removeObject:client];
    nw_connection_cancel(client);
}
- (void)read:(nw_connection_t)client {
    nw_connection_receive_message(client, ^(dispatch_data_t bytes, nw_content_context_t context, bool complete, nw_error_t error) {
        if (![self->_clients containsObject:client]) return;
        nw_protocol_metadata_t meta = context ? nw_content_context_copy_protocol_metadata(context,nw_protocol_copy_ws_definition()) : nil;
        if (error || !meta || nw_ws_metadata_get_opcode(meta)==nw_ws_opcode_close) { [self drop:client]; return; }
        if (nw_ws_metadata_get_opcode(meta)!=nw_ws_opcode_text) { [self read:client]; return; }
        const void *buffer = NULL;
        size_t size = 0;
        __attribute__((objc_precise_lifetime)) dispatch_data_t mapped = bytes ? dispatch_data_create_map(bytes,&buffer,&size) : nil;
        if (!complete || !mapped || !size) { [self drop:client]; return; }
        NSData *data = [NSData dataWithBytes:buffer length:size];
        id request = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        NSData *reply = [NSJSONSerialization dataWithJSONObject:[self reply:request] options:0 error:NULL];
        dispatch_data_t payload = dispatch_data_create(reply.bytes,reply.length,dispatch_get_main_queue(),^{ (void)reply; });
        nw_content_context_t out = nw_content_context_create("reply");
        nw_content_context_set_metadata_for_protocol(out,nw_ws_create_metadata(nw_ws_opcode_text));
        nw_connection_send(client,payload,out,true,^(nw_error_t sendError) {
            if (![self->_clients containsObject:client]) return;
            if (sendError) [self drop:client]; else [self read:client];
        });
    });
}
- (void)start:(BOOL (^)(void))preview {
    if (_listener) return;
    nw_parameters_t params = nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL,NW_PARAMETERS_DEFAULT_CONFIGURATION);
    nw_parameters_set_local_endpoint(params,nw_endpoint_create_host("127.0.0.1","8180"));
    nw_protocol_options_t ws = nw_ws_create_options(nw_ws_version_13);
    nw_ws_options_set_maximum_message_size(ws,32768);
    nw_ws_options_set_auto_reply_ping(ws,true);
    nw_ws_options_set_client_request_handler(ws,dispatch_get_main_queue(),^nw_ws_response_t(nw_ws_request_t req) {
        __block NSUInteger origins = 0;
        __block BOOL allowed = NO;
        nw_ws_request_enumerate_additional_headers(req,^bool(const char *name,const char *value) {
            if (!strcasecmp(name,"Origin")) {
                origins++;
                allowed = !strcmp(value,"https://tikfinity.com") || !strcmp(value,"https://app.tikfinity.com") ||
                          !strcmp(value,"https://tikfinity.zerody.one");
            }
            return true;
        });
        return nw_ws_response_create(allowed && origins==1 ? nw_ws_response_status_accept : nw_ws_response_status_reject,NULL);
    });
    nw_protocol_stack_prepend_application_protocol(nw_parameters_copy_default_protocol_stack(params),ws);
    nw_listener_t listener = nw_listener_create(params);
    if (!listener) { if (self.statusChanged) self.statusChanged(NO,@"Testempfang konnte nicht starten."); return; }
    _preview = [preview copy]; _clients = [NSMutableSet set]; _listener = listener;
    nw_listener_set_queue(listener,dispatch_get_main_queue());
    nw_listener_set_state_changed_handler(listener,^(nw_listener_state_t state,nw_error_t error) {
        if (self->_listener!=listener) return;
        if (state==nw_listener_state_ready && self.statusChanged) self.statusChanged(YES,@"Bereit für ▶ Vorschau in TikFinity");
        if (state==nw_listener_state_failed || state==nw_listener_state_waiting) {
            [self stop];
            if (self.statusChanged) self.statusChanged(NO,@"Testempfang aus · Port 8180 nicht verfügbar");
        }
    });
    nw_listener_set_new_connection_handler(listener,^(nw_connection_t client) {
        if (self->_listener!=listener || self->_clients.count>=16) { nw_connection_cancel(client); return; }
        [self->_clients addObject:client];
        nw_connection_set_queue(client,dispatch_get_main_queue());
        nw_connection_set_state_changed_handler(client,^(nw_connection_state_t state,nw_error_t error) {
            if (state==nw_connection_state_failed && [self->_clients containsObject:client]) [self drop:client];
        });
        nw_connection_start(client);
        [self read:client];
    });
    nw_listener_start(listener);
}
- (void)stop {
    _preview = nil;
    if (_listener) { nw_listener_cancel(_listener); _listener = nil; }
    for (nw_connection_t client in _clients.allObjects) [self drop:client];
}
@end
