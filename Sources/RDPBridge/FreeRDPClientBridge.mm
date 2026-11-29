#import "FreeRDPClientBridge.h"
#import <algorithm>
#import <atomic>
#import <mutex>

#if defined(HAS_FREERDP_XCFRAMEWORK) && HAS_FREERDP_XCFRAMEWORK
#include <freerdp/freerdp.h>
#include <freerdp/addin.h>
#include <freerdp/client.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/gdi/gfx.h>
#include <freerdp/client/channels.h>
#include <freerdp/client/disp.h>
#include <freerdp/client/rdpei.h>
#include <freerdp/client/rdpgfx.h>
#include <freerdp/client/cliprdr.h>
#include <freerdp/channels/channels.h>
#include <freerdp/graphics.h>
#include <freerdp/input.h>
#include <freerdp/codec/color.h>
#include <winpr/synch.h>
#include <winpr/crt.h>
#include <winpr/wlog.h>
#endif

@implementation DuoRDPConnectionOptions
@end

#if defined(HAS_FREERDP_XCFRAMEWORK) && HAS_FREERDP_XCFRAMEWORK

struct DuoRDPContext {
    rdpClientContext common;
    __unsafe_unretained FreeRDPClientBridge *bridge;
    DispClientContext *disp;
    RdpeiClientContext *rdpei;
    RdpgfxClientContext *gfx;
    CliprdrClientContext *cliprdr;
};

struct DuoPointer {
    rdpPointer pointer;
    uint8_t *rgbaBuffer;
    uint32_t width;
    uint32_t height;
    uint32_t xPos;
    uint32_t yPos;
};

@interface FreeRDPClientBridge () {
    freerdp *_instance;
    std::atomic<bool> _running;
    std::atomic<bool> _connected;
    std::mutex _inputMutex;
}
@property (nonatomic, strong, nullable) NSThread *workerThread;
@property (nonatomic, strong, nullable) DuoRDPConnectionOptions *currentOptions;
- (void)emitLog:(NSString *)level message:(NSString *)message;
@end

#pragma mark - FreeRDP Pointer Callbacks

static BOOL duo_pointer_new(rdpContext *context, rdpPointer *pointer) {
    if (!context || !pointer || !context->gdi) return FALSE;
    DuoPointer *ptr = reinterpret_cast<DuoPointer *>(pointer);
    const size_t size = static_cast<size_t>(pointer->width) * static_cast<size_t>(pointer->height) * 4;
    if (size == 0) return TRUE;

    uint8_t *buf = static_cast<uint8_t *>(winpr_aligned_malloc(size, 16));
    if (!buf) return FALSE;

    if (!freerdp_image_copy_from_pointer_data(
            buf,
            PIXEL_FORMAT_RGBA32,
            0, 0, 0,
            pointer->width,
            pointer->height,
            pointer->xorMaskData,
            pointer->lengthXorMask,
            pointer->andMaskData,
            pointer->lengthAndMask,
            pointer->xorBpp,
            &context->gdi->palette)) {
        winpr_aligned_free(buf);
        return FALSE;
    }

    ptr->rgbaBuffer = buf;
    ptr->width = pointer->width;
    ptr->height = pointer->height;
    ptr->xPos = pointer->xPos;
    ptr->yPos = pointer->yPos;
    return TRUE;
}

static void duo_pointer_free(rdpContext *context, rdpPointer *pointer) {
    (void)context;
    if (!pointer) return;
    DuoPointer *ptr = reinterpret_cast<DuoPointer *>(pointer);
    if (ptr->rgbaBuffer) {
        winpr_aligned_free(ptr->rgbaBuffer);
        ptr->rgbaBuffer = nullptr;
    }
}

static BOOL duo_pointer_set(rdpContext *context, rdpPointer *pointer) {
    if (!context || !pointer) return FALSE;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    FreeRDPClientBridge *bridge = ctx->bridge;
    DuoPointer *ptr = reinterpret_cast<DuoPointer *>(pointer);
    if (!bridge) return TRUE;

    NSData *data = nil;
    if (ptr->rgbaBuffer && ptr->width > 0 && ptr->height > 0) {
        data = [NSData dataWithBytes:ptr->rgbaBuffer length:static_cast<NSUInteger>(ptr->width * ptr->height * 4)];
    }
    [bridge.delegate bridgeDidUpdatePointerRGBA:data
                                          width:static_cast<int32_t>(ptr->width)
                                         height:static_cast<int32_t>(ptr->height)
                                        hotspot:CGPointMake(ptr->xPos, ptr->yPos)
                                         isNull:NO
                                      isDefault:NO];
    return TRUE;
}

static BOOL duo_pointer_set_null(rdpContext *context) {
    if (!context) return FALSE;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    FreeRDPClientBridge *bridge = ctx->bridge;
    if (bridge) {
        [bridge.delegate bridgeDidUpdatePointerRGBA:nil width:0 height:0 hotspot:CGPointZero isNull:YES isDefault:NO];
    }
    return TRUE;
}

static BOOL duo_pointer_set_default(rdpContext *context) {
    if (!context) return FALSE;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    FreeRDPClientBridge *bridge = ctx->bridge;
    if (bridge) {
        [bridge.delegate bridgeDidUpdatePointerRGBA:nil width:0 height:0 hotspot:CGPointZero isNull:NO isDefault:YES];
    }
    return TRUE;
}

static BOOL duo_pointer_set_position(rdpContext *context, UINT32 x, UINT32 y) {
    if (!context) return FALSE;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    FreeRDPClientBridge *bridge = ctx->bridge;
    if (bridge) {
        [bridge.delegate bridgeDidMovePointerToX:static_cast<int32_t>(x) y:static_cast<int32_t>(y)];
    }
    return TRUE;
}

#pragma mark - FreeRDP Graphics / Channel / Cert Callbacks

static BOOL duo_begin_paint(rdpContext *context) {
    if (!context || !context->gdi || !context->gdi->primary || !context->gdi->primary->hdc) {
        return FALSE;
    }
    HGDI_WND hwnd = context->gdi->primary->hdc->hwnd;
    if (hwnd && hwnd->invalid) {
        hwnd->invalid->null = TRUE;
        hwnd->ninvalid = 0;
    }
    return TRUE;
}

static BOOL duo_end_paint(rdpContext *context) {
    if (!context || !context->gdi || !context->gdi->primary || !context->gdi->primary->hdc) {
        return FALSE;
    }
    rdpGdi *gdi = context->gdi;
    HGDI_WND hwnd = gdi->primary->hdc->hwnd;
    if (!hwnd || !hwnd->invalid || hwnd->invalid->null) {
        return TRUE;
    }

    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    FreeRDPClientBridge *bridge = ctx->bridge;
    if (!bridge || !gdi->primary_buffer || gdi->width <= 0 || gdi->height <= 0) {
        return TRUE;
    }

    CGRect dirty = CGRectMake(hwnd->invalid->x, hwnd->invalid->y, hwnd->invalid->w, hwnd->invalid->h);
    const size_t totalBytes = static_cast<size_t>(gdi->stride) * static_cast<size_t>(gdi->height);
    NSData *frameData = [NSData dataWithBytes:gdi->primary_buffer length:totalBytes];

    [bridge.delegate bridgeDidReceiveFrameBGRA:frameData
                                         width:gdi->width
                                        height:gdi->height
                                        stride:gdi->stride
                                     dirtyRect:dirty];
    return TRUE;
}

static BOOL duo_desktop_resize(rdpContext *context) {
    if (!context || !context->gdi || !context->settings) return FALSE;
    const UINT32 w = freerdp_settings_get_uint32(context->settings, FreeRDP_DesktopWidth);
    const UINT32 h = freerdp_settings_get_uint32(context->settings, FreeRDP_DesktopHeight);
    if (!gdi_resize(context->gdi, w, h)) return FALSE;

    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    if (ctx->bridge) {
        [ctx->bridge emitLog:@"INFO" message:[NSString stringWithFormat:@"Desktop resized to %ux%u", w, h]];
    }
    return TRUE;
}

static std::mutex gLastWLogErrorMutex;
static NSString *gLastWLogError = nil;

static BOOL duo_wlog_message(const wLogMessage *msg) {
    if (!msg || !msg->TextString) return TRUE;
    if (msg->Level >= WLOG_ERROR) {
        NSString *line = [NSString stringWithFormat:@"[%s] %s",
                          msg->PrefixString ? msg->PrefixString : "freerdp",
                          msg->TextString];
        std::lock_guard<std::mutex> lock(gLastWLogErrorMutex);
        gLastWLogError = line;
    }
    return TRUE;
}

static void duo_init_freerdp_once(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        freerdp_register_addin_provider(freerdp_channels_load_static_addin_entry, 0);

        wLog *root = WLog_GetRoot();
        if (root) {
            WLog_SetLogLevel(root, WLOG_WARN);
            if (WLog_SetLogAppenderType(root, WLOG_APPENDER_CALLBACK)) {
                wLogAppender *appender = WLog_GetLogAppender(root);
                if (appender) {
                    static wLogCallbacks callbacks = { 0 };
                    callbacks.message = duo_wlog_message;
                    WLog_ConfigureAppender(appender, "callbacks", &callbacks);
                }
            }
        }
    });
}

static NSString *duo_take_last_wlog_error(void) {
    std::lock_guard<std::mutex> lock(gLastWLogErrorMutex);
    return gLastWLogError;
}

static void duo_clear_last_wlog_error(void) {
    std::lock_guard<std::mutex> lock(gLastWLogErrorMutex);
    gLastWLogError = nil;
}

static void duo_on_channel_connected(void *context, const ChannelConnectedEventArgs *e) {
    if (!context || !e || !e->name) return;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    rdpContext *rdpCtx = reinterpret_cast<rdpContext *>(context);

    if (strcmp(e->name, RDPGFX_DVC_CHANNEL_NAME) == 0) {
        ctx->gfx = static_cast<RdpgfxClientContext *>(e->pInterface);
        gdi_graphics_pipeline_init(rdpCtx->gdi, ctx->gfx);
        [ctx->bridge emitLog:@"INFO" message:@"Channel connected: RDPGFX (VideoToolbox H.264/AVC444)"];
    } else if (strcmp(e->name, DISP_DVC_CHANNEL_NAME) == 0) {
        ctx->disp = static_cast<DispClientContext *>(e->pInterface);
        [ctx->bridge emitLog:@"INFO" message:@"Channel connected: DISP (Display Control)"];
    } else if (strcmp(e->name, RDPEI_DVC_CHANNEL_NAME) == 0) {
        ctx->rdpei = static_cast<RdpeiClientContext *>(e->pInterface);
        [ctx->bridge emitLog:@"INFO" message:@"Channel connected: RDPEI (Native Multi-Touch)"];
    } else if (strcmp(e->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        ctx->cliprdr = static_cast<CliprdrClientContext *>(e->pInterface);
        [ctx->bridge emitLog:@"INFO" message:@"Channel connected: CLIPRDR (Clipboard)"];
    } else {
        freerdp_client_OnChannelConnectedEventHandler(context, e);
    }
}

static void duo_on_channel_disconnected(void *context, const ChannelDisconnectedEventArgs *e) {
    if (!context || !e || !e->name) return;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    rdpContext *rdpCtx = reinterpret_cast<rdpContext *>(context);

    if (strcmp(e->name, RDPGFX_DVC_CHANNEL_NAME) == 0) {
        gdi_graphics_pipeline_uninit(rdpCtx->gdi, ctx->gfx);
        ctx->gfx = nullptr;
    } else if (strcmp(e->name, DISP_DVC_CHANNEL_NAME) == 0) {
        ctx->disp = nullptr;
    } else if (strcmp(e->name, RDPEI_DVC_CHANNEL_NAME) == 0) {
        ctx->rdpei = nullptr;
    } else if (strcmp(e->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        ctx->cliprdr = nullptr;
    } else {
        freerdp_client_OnChannelDisconnectedEventHandler(context, e);
    }
}

static BOOL duo_pre_connect(freerdp *instance) {
    if (!instance || !instance->context || !instance->context->pubSub || !instance->context->settings) return FALSE;
    rdpSettings *settings = instance->context->settings;
    freerdp_settings_set_uint32(settings, FreeRDP_OsMajorType, OSMAJORTYPE_IOS);
    freerdp_settings_set_uint32(settings, FreeRDP_OsMinorType, OSMINORTYPE_UNSPECIFIED);

    if (PubSub_SubscribeChannelConnected(instance->context->pubSub, duo_on_channel_connected) < 0) return FALSE;
    if (PubSub_SubscribeChannelDisconnected(instance->context->pubSub, duo_on_channel_disconnected) < 0) return FALSE;
    return TRUE;
}

static BOOL duo_post_connect(freerdp *instance) {
    if (!instance || !instance->context) return FALSE;
    rdpContext *context = instance->context;

    if (!gdi_init(instance, PIXEL_FORMAT_BGRA32)) {
        return FALSE;
    }

    context->update->BeginPaint = duo_begin_paint;
    context->update->EndPaint = duo_end_paint;
    context->update->DesktopResize = duo_desktop_resize;

    rdpPointer pointer = WINPR_C_ARRAY_INIT;
    pointer.size = sizeof(DuoPointer);
    pointer.New = duo_pointer_new;
    pointer.Free = duo_pointer_free;
    pointer.Set = duo_pointer_set;
    pointer.SetNull = duo_pointer_set_null;
    pointer.SetDefault = duo_pointer_set_default;
    pointer.SetPosition = duo_pointer_set_position;
    graphics_register_pointer(context->graphics, &pointer);

    return TRUE;
}

static void duo_post_disconnect(freerdp *instance) {
    if (!instance || !instance->context) return;
    PubSub_UnsubscribeChannelConnected(instance->context->pubSub, duo_on_channel_connected);
    PubSub_UnsubscribeChannelDisconnected(instance->context->pubSub, duo_on_channel_disconnected);
    gdi_free(instance);
}

static DWORD duo_verify_certificate_ex(freerdp *instance,
                                       const char *host,
                                       UINT16 port,
                                       const char *common_name,
                                       const char *subject,
                                       const char *issuer,
                                       const char *fingerprint,
                                       DWORD flags) {
    (void)subject;
    (void)issuer;
    if (!instance || !instance->context) return 0;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(instance->context);
    FreeRDPClientBridge *bridge = ctx->bridge;
    if (!bridge || !bridge.delegate) return 0;

    NSString *nsHost = host ? [NSString stringWithUTF8String:host] : @"";
    NSString *nsCN = common_name ? [NSString stringWithUTF8String:common_name] : @"";
    NSString *nsFP = fingerprint ? [NSString stringWithUTF8String:fingerprint] : @"";
    BOOL mismatch = (flags & VERIFY_CERT_FLAG_MISMATCH) != 0;

    BOOL accepted = [bridge.delegate bridgeShouldTrustCertificateHost:nsHost
                                                                 port:port
                                                           commonName:nsCN
                                                          fingerprint:nsFP
                                                           isMismatch:mismatch];
    return accepted ? 1 : 0;
}

static DWORD duo_verify_changed_certificate_ex(freerdp *instance,
                                               const char *host,
                                               UINT16 port,
                                               const char *common_name,
                                               const char *subject,
                                               const char *issuer,
                                               const char *new_fingerprint,
                                               const char *old_subject,
                                               const char *old_issuer,
                                               const char *old_fingerprint,
                                               DWORD flags) {
    (void)old_subject;
    (void)old_issuer;
    (void)old_fingerprint;
    return duo_verify_certificate_ex(instance, host, port, common_name, subject, issuer, new_fingerprint, flags | VERIFY_CERT_FLAG_MISMATCH);
}

@implementation FreeRDPClientBridge

- (instancetype)init {
    self = [super init];
    if (self) {
        _running.store(false);
        _connected.store(false);
    }
    return self;
}

- (void)dealloc {
    [self disconnect];
}

- (BOOL)isConnected {
    return _connected.load();
}

- (void)emitLog:(NSString *)level message:(NSString *)message {
    [self.delegate bridgeDidLogLevel:level message:message];
}

- (void)connectWithOptions:(DuoRDPConnectionOptions *)options {
    [self disconnect];
    self.currentOptions = options;
    _running.store(true);

    self.workerThread = [[NSThread alloc] initWithTarget:self selector:@selector(sessionThreadMain) object:nil];
    self.workerThread.name = @"com.remotectrl.freerdp.session";
    self.workerThread.qualityOfService = NSQualityOfServiceUserInteractive;
    [self.workerThread start];
}

- (void)disconnect {
    _running.store(false);
    if (_instance) {
        freerdp_abort_connect_context(_instance->context);
    }
}

- (void)sessionThreadMain {
    @autoreleasepool {
        DuoRDPConnectionOptions *opts = self.currentOptions;
        if (!opts) return;

        duo_init_freerdp_once();
        duo_clear_last_wlog_error();

        [self emitLog:@"INFO" message:[NSString stringWithFormat:@"Connecting to %@:%u (%@)", opts.hostname, opts.port, opts.transportMode == DuoRDPTransportModeAutoUDP ? @"UDP+TCP" : @"TCP"]];

        freerdp *instance = freerdp_new();
        if (!instance) {
            [self.delegate bridgeDidDisconnectWithError:@"freerdp_new() 分配失败"];
            return;
        }

        instance->PreConnect = duo_pre_connect;
        instance->PostConnect = duo_post_connect;
        instance->PostDisconnect = duo_post_disconnect;
        instance->LoadChannels = freerdp_client_load_channels;
        instance->VerifyCertificateEx = duo_verify_certificate_ex;
        instance->VerifyChangedCertificateEx = duo_verify_changed_certificate_ex;
        instance->ContextSize = sizeof(DuoRDPContext);

        if (!freerdp_context_new(instance)) {
            freerdp_free(instance);
            [self.delegate bridgeDidDisconnectWithError:@"freerdp_context_new() 初始化失败"];
            return;
        }

        DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(instance->context);
        ctx->bridge = self;
        _instance = instance;

        rdpSettings *settings = instance->context->settings;

        // Ensure writable sandbox paths for FreeRDP 3.x config/cert cache
        NSString *cacheDir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject
                              stringByAppendingPathComponent:@"freerdp"];
        if (cacheDir.length > 0) {
            [[NSFileManager defaultManager] createDirectoryAtPath:cacheDir withIntermediateDirectories:YES attributes:nil error:nil];
            freerdp_settings_set_string(settings, FreeRDP_ConfigPath, cacheDir.UTF8String);
        }
        freerdp_settings_set_string(settings, FreeRDP_HomePath, NSHomeDirectory().UTF8String);

        uint32_t safeW = std::max<uint32_t>(640, std::min<uint32_t>(4096, opts.desktopWidth));
        safeW &= ~1u; // FreeRDP requires even desktop width
        uint32_t safeH = std::max<uint32_t>(480, std::min<uint32_t>(4096, opts.desktopHeight));

        freerdp_settings_set_string(settings, FreeRDP_ServerHostname, opts.hostname.UTF8String);
        freerdp_settings_set_uint32(settings, FreeRDP_ServerPort, opts.port);
        if (opts.username.length > 0) {
            freerdp_settings_set_string(settings, FreeRDP_Username, opts.username.UTF8String);
        }
        if (opts.password.length > 0) {
            freerdp_settings_set_string(settings, FreeRDP_Password, opts.password.UTF8String);
        }
        if (opts.domain.length > 0) {
            freerdp_settings_set_string(settings, FreeRDP_Domain, opts.domain.UTF8String);
        }
        freerdp_settings_set_string(settings, FreeRDP_ClientHostname, "iPhone-Duo");
        freerdp_settings_set_uint32(settings, FreeRDP_DesktopWidth, safeW);
        freerdp_settings_set_uint32(settings, FreeRDP_DesktopHeight, safeH);
        freerdp_settings_set_uint32(settings, FreeRDP_ColorDepth, 32);

        // Modern graphics pipeline + Apple VideoToolbox H.264 / AVC444
        freerdp_settings_set_bool(settings, FreeRDP_SupportDynamicChannels, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_SupportGraphicsPipeline, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_RemoteFxCodec, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_FastPathOutput, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_FastPathInput, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_FrameMarkerCommandEnabled, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_UnicodeInput, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_NetworkAutoDetect, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_AutoReconnectionEnabled, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_SupportDisplayControl, TRUE);
        freerdp_settings_set_bool(settings, FreeRDP_RedirectClipboard, opts.enableClipboard ? TRUE : FALSE);
        // AudioPlayback disabled until iOS CoreAudio rdpsnd backend is bundled
        freerdp_settings_set_bool(settings, FreeRDP_AudioPlayback, FALSE);
        freerdp_settings_set_bool(settings, FreeRDP_MultiTouchInput, opts.enableMultiTouch ? TRUE : FALSE);
        freerdp_settings_set_bool(settings, FreeRDP_SoftwareGdi, TRUE);

        switch (opts.codecMode) {
            case DuoRDPCodecModeAVC444:
                freerdp_settings_set_bool(settings, FreeRDP_GfxH264, TRUE);
                freerdp_settings_set_bool(settings, FreeRDP_GfxAVC444, TRUE);
                freerdp_settings_set_bool(settings, FreeRDP_GfxAVC444v2, TRUE);
                break;
            case DuoRDPCodecModeAVC420:
                freerdp_settings_set_bool(settings, FreeRDP_GfxH264, TRUE);
                freerdp_settings_set_bool(settings, FreeRDP_GfxAVC444, FALSE);
                freerdp_settings_set_bool(settings, FreeRDP_GfxAVC444v2, FALSE);
                break;
            case DuoRDPCodecModeRemoteFX:
                freerdp_settings_set_bool(settings, FreeRDP_GfxH264, FALSE);
                freerdp_settings_set_bool(settings, FreeRDP_GfxAVC444, FALSE);
                freerdp_settings_set_bool(settings, FreeRDP_GfxAVC444v2, FALSE);
                break;
        }

        if (opts.transportMode == DuoRDPTransportModeAutoUDP) {
            freerdp_settings_set_bool(settings, FreeRDP_SupportMultitransport, TRUE);
            freerdp_settings_set_uint32(settings, FreeRDP_MultitransportFlags,
                                        TRANSPORT_TYPE_UDP_FECR | TRANSPORT_TYPE_UDP_FECL | TRANSPORT_TYPE_UDP_PREFERRED);
        } else {
            freerdp_settings_set_bool(settings, FreeRDP_SupportMultitransport, FALSE);
            freerdp_settings_set_uint32(settings, FreeRDP_MultitransportFlags, 0);
        }

        if (!freerdp_connect(instance)) {
            const UINT32 err = freerdp_get_last_error(instance->context);
            NSString *detail = duo_take_last_wlog_error();
            NSString *msg = detail.length > 0
                ? [NSString stringWithFormat:@"连接失败 (0x%08X): %s\n%@", err, freerdp_get_last_error_string(err), detail]
                : [NSString stringWithFormat:@"连接失败 (0x%08X): %s", err, freerdp_get_last_error_string(err)];
            [self emitLog:@"ERROR" message:msg];
            freerdp_context_free(instance);
            freerdp_free(instance);
            _instance = nullptr;
            _running.store(false);
            [self.delegate bridgeDidDisconnectWithError:msg];
            return;
        }

        _connected.store(true);
        NSString *transportDesc = opts.transportMode == DuoRDPTransportModeAutoUDP ? @"UDP/TCP 自适应" : @"TCP";
        [self.delegate bridgeDidConnectWithWidth:static_cast<int32_t>(opts.desktopWidth)
                                          height:static_cast<int32_t>(opts.desktopHeight)
                                transportSummary:transportDesc];

        NSString *disconnectReason = nil;
        HANDLE handles[MAXIMUM_WAIT_OBJECTS] = { 0 };

        while (_running.load() && !freerdp_shall_disconnect_context(instance->context)) {
            DWORD count = freerdp_get_event_handles(instance->context, handles, MAXIMUM_WAIT_OBJECTS);
            if (count == 0) {
                disconnectReason = @"事件句柄获取失败";
                break;
            }
            DWORD status = WaitForMultipleObjects(count, handles, FALSE, 50);
            if (status == WAIT_FAILED) {
                disconnectReason = @"等待网络事件失败";
                break;
            }
            if (!freerdp_check_event_handles(instance->context)) {
                const UINT32 err = freerdp_get_last_error(instance->context);
                if (err != FREERDP_ERROR_NONE) {
                    disconnectReason = [NSString stringWithFormat:@"会话中断 (0x%08X): %s",
                                        err, freerdp_get_last_error_string(err)];
                }
                break;
            }
        }

        _connected.store(false);
        _running.store(false);
        freerdp_disconnect(instance);
        freerdp_context_free(instance);
        freerdp_free(instance);
        _instance = nullptr;

        [self.delegate bridgeDidDisconnectWithError:disconnectReason];
    }
}

#pragma mark - Input & Channel Dispatch

- (void)sendMouseFlags:(uint16_t)flags x:(uint16_t)x y:(uint16_t)y {
    std::lock_guard<std::mutex> lock(_inputMutex);
    if (!_connected.load() || !_instance || !_instance->context || !_instance->context->input) return;
    freerdp_input_send_mouse_event(_instance->context->input, flags, x, y);
}

- (void)sendExtendedMouseFlags:(uint16_t)flags x:(uint16_t)x y:(uint16_t)y {
    std::lock_guard<std::mutex> lock(_inputMutex);
    if (!_connected.load() || !_instance || !_instance->context || !_instance->context->input) return;
    freerdp_input_send_extended_mouse_event(_instance->context->input, flags, x, y);
}

- (void)sendScancode:(uint16_t)scancode isDown:(BOOL)isDown isExtended:(BOOL)isExtended {
    std::lock_guard<std::mutex> lock(_inputMutex);
    if (!_connected.load() || !_instance || !_instance->context || !_instance->context->input) return;
    freerdp_input_send_keyboard_event_ex(_instance->context->input, isDown ? TRUE : FALSE, FALSE,
                                         isExtended ? (scancode | KBDEXT) : scancode);
}

- (void)sendUnicodeCodeUnit:(uint16_t)codeUnit isDown:(BOOL)isDown {
    std::lock_guard<std::mutex> lock(_inputMutex);
    if (!_connected.load() || !_instance || !_instance->context || !_instance->context->input) return;
    UINT16 flags = isDown ? KBD_FLAGS_DOWN : KBD_FLAGS_RELEASE;
    freerdp_input_send_unicode_keyboard_event(_instance->context->input, flags, codeUnit);
}

- (void)requestDesktopResizeWidth:(uint32_t)width height:(uint32_t)height scaleFactor:(uint32_t)scaleFactor {
    std::lock_guard<std::mutex> lock(_inputMutex);
    if (!_connected.load() || !_instance || !_instance->context) return;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(_instance->context);
    if (!ctx->disp || !ctx->disp->SendMonitorLayout) return;

    DISPLAY_CONTROL_MONITOR_LAYOUT layout = { 0 };
    layout.Flags = DISPLAY_CONTROL_MONITOR_PRIMARY;
    layout.Left = 0;
    layout.Top = 0;
    layout.Width = width - (width % 2);
    layout.Height = height;
    layout.PhysicalWidth = layout.Width;
    layout.PhysicalHeight = layout.Height;
    layout.Orientation = ORIENTATION_LANDSCAPE;
    layout.DesktopScaleFactor = scaleFactor;
    layout.DeviceScaleFactor = 100;

    ctx->disp->SendMonitorLayout(ctx->disp, 1, &layout);
}

- (void)sendTouchBeginWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {
    std::lock_guard<std::mutex> lock(_inputMutex);
    if (!_connected.load() || !_instance || !_instance->context) return;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(_instance->context);
    if (ctx->rdpei && ctx->rdpei->TouchBegin) {
        ctx->rdpei->TouchBegin(ctx->rdpei, touchID, x, y, nullptr);
    }
}

- (void)sendTouchUpdateWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {
    std::lock_guard<std::mutex> lock(_inputMutex);
    if (!_connected.load() || !_instance || !_instance->context) return;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(_instance->context);
    if (ctx->rdpei && ctx->rdpei->TouchUpdate) {
        ctx->rdpei->TouchUpdate(ctx->rdpei, touchID, x, y, nullptr);
    }
}

- (void)sendTouchEndWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {
    std::lock_guard<std::mutex> lock(_inputMutex);
    if (!_connected.load() || !_instance || !_instance->context) return;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(_instance->context);
    if (ctx->rdpei && ctx->rdpei->TouchEnd) {
        ctx->rdpei->TouchEnd(ctx->rdpei, touchID, x, y, nullptr);
    }
}

@end

#else

@implementation FreeRDPClientBridge
- (BOOL)isConnected { return NO; }
- (void)connectWithOptions:(DuoRDPConnectionOptions *)options {
    (void)options;
    [self.delegate bridgeDidDisconnectWithError:@"FreeRDP.xcframework 未链接，请先运行 build-freerdp 流水线"];
}
- (void)disconnect {}
- (void)sendMouseFlags:(uint16_t)flags x:(uint16_t)x y:(uint16_t)y {}
- (void)sendExtendedMouseFlags:(uint16_t)flags x:(uint16_t)x y:(uint16_t)y {}
- (void)sendScancode:(uint16_t)scancode isDown:(BOOL)isDown isExtended:(BOOL)isExtended {}
- (void)sendUnicodeCodeUnit:(uint16_t)codeUnit isDown:(BOOL)isDown {}
- (void)requestDesktopResizeWidth:(uint32_t)width height:(uint32_t)height scaleFactor:(uint32_t)scaleFactor {}
- (void)sendTouchBeginWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {}
- (void)sendTouchUpdateWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {}
- (void)sendTouchEndWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {}
@end

#endif
