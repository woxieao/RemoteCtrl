#import "FreeRDPClientBridge.h"
#import <algorithm>
#import <atomic>
#import <deque>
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
    bool hasPendingResize;
    uint32_t pendingResizeWidth;
    uint32_t pendingResizeHeight;
    uint32_t pendingResizeScale;
    bool cliprdrReady;
    UINT32 clipPendingServerFormatId;
};

static constexpr UINT32 kDuoCFText = 1;
static constexpr UINT32 kDuoCFUnicodeText = 13;

struct DuoPointer {
    rdpPointer pointer;
    uint8_t *rgbaBuffer;
    uint32_t width;
    uint32_t height;
    uint32_t xPos;
    uint32_t yPos;
};

enum class DuoInputKind : uint8_t {
    Mouse,
    ExtendedMouse,
    Scancode,
    Unicode,
    Resize,
    ClipboardText,
    TouchBegin,
    TouchUpdate,
    TouchEnd
};

struct DuoInputCommand {
    DuoInputKind kind;
    uint16_t flags = 0;
    uint16_t x = 0;
    uint16_t y = 0;
    uint16_t code = 0;
    bool isDown = false;
    bool isExtended = false;
    uint32_t width = 0;
    uint32_t height = 0;
    uint32_t scaleFactor = 150;
    int32_t touchID = 0;
    int32_t touchX = 0;
    int32_t touchY = 0;
};

@interface FreeRDPClientBridge () {
    freerdp *_instance;
    HANDLE _inputEvent;
    std::atomic<uint64_t> _sessionGeneration;
    std::atomic<bool> _running;
    std::atomic<bool> _connected;
    std::mutex _instanceMutex;
    std::mutex _inputMutex;
    std::deque<DuoInputCommand> _inputQueue;
    std::mutex _clipboardMutex;
    NSString *_localClipboardText;
}
@property (nonatomic, strong, nullable) NSThread *workerThread;
@property (nonatomic, strong, nullable) DuoRDPConnectionOptions *currentOptions;
- (void)emitLog:(NSString *)level message:(NSString *)message;
- (nullable NSString *)copyLocalClipboardText;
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

    @autoreleasepool {
        NSData *data = nil;
        if (ptr->rgbaBuffer && ptr->width > 0 && ptr->height > 0) {
            data = [[NSData alloc] initWithBytes:ptr->rgbaBuffer
                                          length:static_cast<NSUInteger>(ptr->width * ptr->height * 4)];
        }
        [bridge.delegate bridgeDidUpdatePointerRGBA:data
                                              width:static_cast<int32_t>(ptr->width)
                                             height:static_cast<int32_t>(ptr->height)
                                            hotspot:CGPointMake(ptr->xPos, ptr->yPos)
                                             isNull:NO
                                          isDefault:NO];
    }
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

    // Explicit autoreleasepool + alloc/init prevents 9MB/frame autoreleased NSData OOM jetsam kills.
    @autoreleasepool {
        CGRect dirty = CGRectMake(hwnd->invalid->x, hwnd->invalid->y, hwnd->invalid->w, hwnd->invalid->h);
        const size_t totalBytes = static_cast<size_t>(gdi->stride) * static_cast<size_t>(gdi->height);
        NSData *frameData = [[NSData alloc] initWithBytes:gdi->primary_buffer length:totalBytes];

        [bridge.delegate bridgeDidReceiveFrameBGRA:frameData
                                             width:gdi->width
                                            height:gdi->height
                                            stride:gdi->stride
                                         dirtyRect:dirty];
    }
    return TRUE;
}

static BOOL duo_desktop_resize(rdpContext *context) {
    if (!context || !context->gdi || !context->settings) return FALSE;
    const UINT32 w = freerdp_settings_get_uint32(context->settings, FreeRDP_DesktopWidth);
    const UINT32 h = freerdp_settings_get_uint32(context->settings, FreeRDP_DesktopHeight);
    if (static_cast<UINT32>(context->gdi->width) != w || static_cast<UINT32>(context->gdi->height) != h) {
        if (!gdi_resize(context->gdi, w, h)) return FALSE;
    }

    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(context);
    if (ctx->bridge) {
        @autoreleasepool {
            [ctx->bridge emitLog:@"INFO" message:[NSString stringWithFormat:@"桌面分辨率已自适应 -> %ux%u", w, h]];
        }
    }
    return TRUE;
}

static std::mutex gLastWLogErrorMutex;
static NSString *gLastWLogError = nil;
static __weak FreeRDPClientBridge *gActiveLogBridge = nil;

static BOOL duo_wlog_message(const wLogMessage *msg) {
    if (!msg || !msg->TextString) return TRUE;
    if (msg->Level >= WLOG_ERROR) {
        @autoreleasepool {
            NSString *line = [[NSString alloc] initWithFormat:@"[%s] %s",
                              msg->PrefixString ? msg->PrefixString : "freerdp",
                              msg->TextString];
            FreeRDPClientBridge *activeBridge = nil;
            {
                std::lock_guard<std::mutex> lock(gLastWLogErrorMutex);
                gLastWLogError = line;
                activeBridge = gActiveLogBridge;
            }
            if (activeBridge) {
                [activeBridge emitLog:@"WARN" message:[NSString stringWithFormat:@"FreeRDP: %@", line]];
            }
        }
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

static void duo_send_monitor_layout(DuoRDPContext *ctx, uint32_t width, uint32_t height, uint32_t scaleFactor) {
    if (!ctx || !ctx->disp || !ctx->disp->SendMonitorLayout) return;
    uint32_t safeW = std::max<uint32_t>(640, std::min<uint32_t>(3840, width)) & ~3u;
    uint32_t safeH = std::max<uint32_t>(480, std::min<uint32_t>(2400, height)) & ~3u;
    uint32_t scale = std::max<uint32_t>(100, std::min<uint32_t>(200, scaleFactor));
    DISPLAY_CONTROL_MONITOR_LAYOUT layout = { 0 };
    layout.Flags = DISPLAY_CONTROL_MONITOR_PRIMARY;
    layout.Left = 0;
    layout.Top = 0;
    layout.Width = safeW;
    layout.Height = safeH;
    // Per [MS-RDPEDISP]: PhysicalWidth/Height are in millimeters (0 = auto),
    // and Orientation is 0° rotation (ORIENTATION_LANDSCAPE) even when Height > Width.
    layout.PhysicalWidth = 0;
    layout.PhysicalHeight = 0;
    layout.Orientation = ORIENTATION_LANDSCAPE;
    layout.DesktopScaleFactor = scale;
    layout.DeviceScaleFactor = 100;
    ctx->disp->SendMonitorLayout(ctx->disp, 1, &layout);
}

#pragma mark - FreeRDP CLIPRDR (MS-RDPECLIP Bidirectional Text Clipboard)

static UINT duo_cliprdr_send_client_capabilities(CliprdrClientContext *cliprdr) {
    if (!cliprdr || !cliprdr->ClientCapabilities) return CHANNEL_RC_OK;
    CLIPRDR_GENERAL_CAPABILITY_SET generalCap = { 0 };
    generalCap.capabilitySetType = CB_CAPSTYPE_GENERAL;
    generalCap.capabilitySetLength = CB_CAPSTYPE_GENERAL_LEN;
    generalCap.version = CB_CAPS_VERSION_2;
    generalCap.generalFlags = CB_USE_LONG_FORMAT_NAMES;

    CLIPRDR_CAPABILITIES caps = { 0 };
    caps.cCapabilitiesSets = 1;
    caps.capabilitySets = reinterpret_cast<CLIPRDR_CAPABILITY_SET *>(&generalCap);
    return cliprdr->ClientCapabilities(cliprdr, &caps);
}

static UINT duo_cliprdr_send_format_list(CliprdrClientContext *cliprdr, bool advertiseText) {
    if (!cliprdr || !cliprdr->ClientFormatList) return CHANNEL_RC_OK;
    CLIPRDR_FORMAT formats[2] = { { 0 }, { 0 } };
    CLIPRDR_FORMAT_LIST list = { 0 };
    list.common.msgType = CB_FORMAT_LIST;
    if (advertiseText) {
        formats[0].formatId = kDuoCFUnicodeText;
        formats[0].formatName = nullptr;
        formats[1].formatId = kDuoCFText;
        formats[1].formatName = nullptr;
        list.numFormats = 2;
        list.formats = formats;
    } else {
        list.numFormats = 0;
        list.formats = nullptr;
    }
    return cliprdr->ClientFormatList(cliprdr, &list);
}

static UINT duo_cliprdr_server_capabilities(CliprdrClientContext *context, const CLIPRDR_CAPABILITIES *capabilities) {
    (void)context;
    (void)capabilities;
    return CHANNEL_RC_OK;
}

static UINT duo_cliprdr_monitor_ready(CliprdrClientContext *context, const CLIPRDR_MONITOR_READY *monitorReady) {
    (void)monitorReady;
    if (!context) return CHANNEL_RC_OK;
    DuoRDPContext *ctx = static_cast<DuoRDPContext *>(context->custom);
    const UINT capRc = duo_cliprdr_send_client_capabilities(context);
    (void)capRc;
    // Complete CLIPRDR handshake with an empty FormatList so existing Windows clipboard (e.g. copied files) stays intact.
    const UINT listRc = duo_cliprdr_send_format_list(context, false);
    (void)listRc;
    if (ctx) {
        ctx->cliprdrReady = true;
    }
    return CHANNEL_RC_OK;
}

static UINT duo_cliprdr_server_format_list(CliprdrClientContext *context, const CLIPRDR_FORMAT_LIST *formatList) {
    if (!context) return CHANNEL_RC_OK;
    DuoRDPContext *ctx = static_cast<DuoRDPContext *>(context->custom);

    if (context->ClientFormatListResponse) {
        CLIPRDR_FORMAT_LIST_RESPONSE resp = { 0 };
        resp.common.msgType = CB_FORMAT_LIST_RESPONSE;
        resp.common.msgFlags = CB_RESPONSE_OK;
        const UINT ackRc = context->ClientFormatListResponse(context, &resp);
        (void)ackRc;
    }

    if (!ctx || !formatList || !formatList->formats) return CHANNEL_RC_OK;

    UINT32 chosenFormat = 0;
    for (UINT32 i = 0; i < formatList->numFormats; ++i) {
        const UINT32 fmtId = formatList->formats[i].formatId;
        if (fmtId == kDuoCFUnicodeText) {
            chosenFormat = kDuoCFUnicodeText;
            break;
        }
        if (fmtId == kDuoCFText && chosenFormat == 0) {
            chosenFormat = kDuoCFText;
        }
    }

    // Only pull plain text formats; leave file copies (CF_HDROP) & rich binary objects completely undisturbed on Windows.
    if (chosenFormat != 0 && context->ClientFormatDataRequest) {
        ctx->clipPendingServerFormatId = chosenFormat;
        CLIPRDR_FORMAT_DATA_REQUEST req = { 0 };
        req.common.msgType = CB_FORMAT_DATA_REQUEST;
        req.requestedFormatId = chosenFormat;
        const UINT reqRc = context->ClientFormatDataRequest(context, &req);
        (void)reqRc;
    }
    return CHANNEL_RC_OK;
}

static UINT duo_cliprdr_server_format_list_response(CliprdrClientContext *context,
                                                    const CLIPRDR_FORMAT_LIST_RESPONSE *formatListResponse) {
    (void)context;
    (void)formatListResponse;
    return CHANNEL_RC_OK;
}

static UINT duo_cliprdr_server_format_data_request(CliprdrClientContext *context,
                                                   const CLIPRDR_FORMAT_DATA_REQUEST *request) {
    if (!context || !context->ClientFormatDataResponse) return CHANNEL_RC_OK;
    DuoRDPContext *ctx = static_cast<DuoRDPContext *>(context->custom);
    CLIPRDR_FORMAT_DATA_RESPONSE resp = { 0 };
    resp.common.msgType = CB_FORMAT_DATA_RESPONSE;

    @autoreleasepool {
        NSString *localText = (ctx && ctx->bridge) ? [ctx->bridge copyLocalClipboardText] : nil;
        if (localText && request && (request->requestedFormatId == kDuoCFUnicodeText || request->requestedFormatId == kDuoCFText)) {
            NSMutableData *payload = nil;
            if (request->requestedFormatId == kDuoCFUnicodeText) {
                NSData *utf16 = [localText dataUsingEncoding:NSUTF16LittleEndianStringEncoding];
                payload = [NSMutableData dataWithData:utf16 ?: [NSData data]];
                const uint16_t nul16 = 0;
                [payload appendBytes:&nul16 length:sizeof(nul16)];
            } else {
                NSData *utf8 = [localText dataUsingEncoding:NSUTF8StringEncoding];
                payload = [NSMutableData dataWithData:utf8 ?: [NSData data]];
                const uint8_t nul8 = 0;
                [payload appendBytes:&nul8 length:sizeof(nul8)];
            }
            resp.common.msgFlags = CB_RESPONSE_OK;
            resp.common.dataLen = static_cast<UINT32>(payload.length);
            resp.requestedFormatData = static_cast<const BYTE *>(payload.bytes);
            return context->ClientFormatDataResponse(context, &resp);
        }

        resp.common.msgFlags = CB_RESPONSE_FAIL;
        resp.common.dataLen = 0;
        resp.requestedFormatData = nullptr;
        return context->ClientFormatDataResponse(context, &resp);
    }
}

static UINT duo_cliprdr_server_format_data_response(CliprdrClientContext *context,
                                                    const CLIPRDR_FORMAT_DATA_RESPONSE *response) {
    if (!context || !response) return CHANNEL_RC_OK;
    if ((response->common.msgFlags & CB_RESPONSE_OK) == 0) return CHANNEL_RC_OK;
    if (!response->requestedFormatData || response->common.dataLen == 0) return CHANNEL_RC_OK;

    DuoRDPContext *ctx = static_cast<DuoRDPContext *>(context->custom);
    if (!ctx || !ctx->bridge || !ctx->bridge.delegate) return CHANNEL_RC_OK;

    @autoreleasepool {
        NSString *decoded = nil;
        if (ctx->clipPendingServerFormatId == kDuoCFUnicodeText) {
            NSUInteger byteLen = static_cast<NSUInteger>(response->common.dataLen);
            const uint16_t *units = reinterpret_cast<const uint16_t *>(response->requestedFormatData);
            NSUInteger unitCount = byteLen / 2;
            while (unitCount > 0 && units[unitCount - 1] == 0) {
                unitCount--;
            }
            if (unitCount > 0) {
                decoded = [[NSString alloc] initWithBytes:response->requestedFormatData
                                                   length:unitCount * 2
                                                 encoding:NSUTF16LittleEndianStringEncoding];
            }
        } else if (ctx->clipPendingServerFormatId == kDuoCFText) {
            NSUInteger byteLen = static_cast<NSUInteger>(response->common.dataLen);
            const uint8_t *bytes = response->requestedFormatData;
            while (byteLen > 0 && bytes[byteLen - 1] == 0) {
                byteLen--;
            }
            if (byteLen > 0) {
                decoded = [[NSString alloc] initWithBytes:bytes length:byteLen encoding:NSUTF8StringEncoding];
                if (!decoded) {
                    decoded = [[NSString alloc] initWithBytes:bytes length:byteLen encoding:NSISOLatin1StringEncoding];
                }
            }
        }

        if (decoded && decoded.length > 0) {
            NSString *normalized = [decoded stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
            [ctx->bridge.delegate bridgeDidReceiveClipboardText:normalized];
        }
    }
    return CHANNEL_RC_OK;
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
        [ctx->bridge emitLog:@"INFO" message:@"Channel connected: DISP (动态自适应分辨率已就绪)"];
        if (ctx->hasPendingResize && ctx->disp && ctx->disp->SendMonitorLayout) {
            uint32_t pw = ctx->pendingResizeWidth;
            uint32_t ph = ctx->pendingResizeHeight;
            uint32_t ps = ctx->pendingResizeScale;
            ctx->hasPendingResize = false;
            duo_send_monitor_layout(ctx, pw, ph, ps);
            [ctx->bridge emitLog:@"INFO" message:[NSString stringWithFormat:@"DISP 就绪 -> 补发挂起自适应分辨率 %ux%u @%u%%", pw, ph, ps]];
        }
        if (ctx->bridge && ctx->bridge.delegate) {
            [ctx->bridge.delegate bridgeDidReadyDynamicDisplay];
        }
    } else if (strcmp(e->name, RDPEI_DVC_CHANNEL_NAME) == 0) {
        ctx->rdpei = static_cast<RdpeiClientContext *>(e->pInterface);
        [ctx->bridge emitLog:@"INFO" message:@"Channel connected: RDPEI (Native Multi-Touch)"];
    } else if (strcmp(e->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        ctx->cliprdr = static_cast<CliprdrClientContext *>(e->pInterface);
        if (ctx->cliprdr) {
            ctx->cliprdr->custom = ctx;
            ctx->cliprdr->ServerCapabilities = duo_cliprdr_server_capabilities;
            ctx->cliprdr->MonitorReady = duo_cliprdr_monitor_ready;
            ctx->cliprdr->ServerFormatList = duo_cliprdr_server_format_list;
            ctx->cliprdr->ServerFormatListResponse = duo_cliprdr_server_format_list_response;
            ctx->cliprdr->ServerFormatDataRequest = duo_cliprdr_server_format_data_request;
            ctx->cliprdr->ServerFormatDataResponse = duo_cliprdr_server_format_data_response;
        }
        [ctx->bridge emitLog:@"INFO" message:@"Channel connected: CLIPRDR (双向剪贴板已就绪)"];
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
        if (ctx->cliprdr) {
            ctx->cliprdr->custom = nullptr;
        }
        ctx->cliprdr = nullptr;
        ctx->cliprdrReady = false;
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

    @autoreleasepool {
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
        _sessionGeneration.store(0);
        _running.store(false);
        _connected.store(false);
        _inputEvent = CreateEvent(NULL, TRUE, FALSE, NULL);
    }
    return self;
}

- (void)dealloc {
    [self disconnect];
    if (_inputEvent) {
        CloseHandle(_inputEvent);
        _inputEvent = nullptr;
    }
}

- (BOOL)isConnected {
    return _connected.load();
}

- (void)emitLog:(NSString *)level message:(NSString *)message {
    [self.delegate bridgeDidLogLevel:level message:message];
}

- (void)enqueueInputCommand:(const DuoInputCommand &)cmd {
    if (!_connected.load()) return;
    {
        std::lock_guard<std::mutex> lock(_inputMutex);
        // Coalesce consecutive pure pointer moves (PTR_FLAGS_MOVE == 0x0800) so 120Hz gestures never queue-bloat
        if (cmd.kind == DuoInputKind::Mouse && cmd.flags == 0x0800 && !_inputQueue.empty()) {
            DuoInputCommand &back = _inputQueue.back();
            if (back.kind == DuoInputKind::Mouse && back.flags == 0x0800) {
                back.x = cmd.x;
                back.y = cmd.y;
                if (_inputEvent) SetEvent(_inputEvent);
                return;
            }
        }
        // Coalesce consecutive resize requests to only send the latest viewport size
        if (cmd.kind == DuoInputKind::Resize && !_inputQueue.empty() && _inputQueue.back().kind == DuoInputKind::Resize) {
            _inputQueue.back() = cmd;
            if (_inputEvent) SetEvent(_inputEvent);
            return;
        }
        _inputQueue.push_back(cmd);
    }
    if (_inputEvent) {
        SetEvent(_inputEvent);
    }
}

- (void)drainInputQueueOnWorkerThread:(freerdp *)instance {
    if (!instance || !instance->context) return;

    std::deque<DuoInputCommand> batch;
    {
        std::lock_guard<std::mutex> lock(_inputMutex);
        if (_inputQueue.empty()) {
            if (_inputEvent) ResetEvent(_inputEvent);
            return;
        }
        batch.swap(_inputQueue);
        if (_inputEvent) ResetEvent(_inputEvent);
    }

    rdpInput *input = instance->context->input;
    DuoRDPContext *ctx = reinterpret_cast<DuoRDPContext *>(instance->context);

    for (const auto &cmd : batch) {
        switch (cmd.kind) {
            case DuoInputKind::Mouse:
                if (input) freerdp_input_send_mouse_event(input, cmd.flags, cmd.x, cmd.y);
                break;
            case DuoInputKind::ExtendedMouse:
                if (input) freerdp_input_send_extended_mouse_event(input, cmd.flags, cmd.x, cmd.y);
                break;
            case DuoInputKind::Scancode:
                if (input) {
                    freerdp_input_send_keyboard_event_ex(input, cmd.isDown ? TRUE : FALSE, FALSE,
                                                         cmd.isExtended ? (cmd.code | KBDEXT) : cmd.code);
                }
                break;
            case DuoInputKind::Unicode:
                if (input) {
                    UINT16 uFlags = cmd.isDown ? KBD_FLAGS_DOWN : KBD_FLAGS_RELEASE;
                    freerdp_input_send_unicode_keyboard_event(input, uFlags, cmd.code);
                }
                break;
            case DuoInputKind::Resize:
                if (ctx->disp && ctx->disp->SendMonitorLayout) {
                    ctx->hasPendingResize = false;
                    duo_send_monitor_layout(ctx, cmd.width, cmd.height, cmd.scaleFactor);
                } else {
                    ctx->hasPendingResize = true;
                    ctx->pendingResizeWidth = cmd.width;
                    ctx->pendingResizeHeight = cmd.height;
                    ctx->pendingResizeScale = cmd.scaleFactor;
                    [self emitLog:@"INFO" message:[NSString stringWithFormat:@"DISP 尚未就绪，暂存分辨率 %ux%u 等待通道连接后补发", cmd.width, cmd.height]];
                }
                break;
            case DuoInputKind::ClipboardText:
                if (ctx->cliprdr && ctx->cliprdrReady && ctx->cliprdr->ClientFormatList) {
                    const UINT clipRc = duo_cliprdr_send_format_list(ctx->cliprdr, true);
                    (void)clipRc;
                }
                break;
            case DuoInputKind::TouchBegin:
                if (ctx->rdpei && ctx->rdpei->TouchBegin) {
                    ctx->rdpei->TouchBegin(ctx->rdpei, cmd.touchID, cmd.touchX, cmd.touchY, nullptr);
                }
                break;
            case DuoInputKind::TouchUpdate:
                if (ctx->rdpei && ctx->rdpei->TouchUpdate) {
                    ctx->rdpei->TouchUpdate(ctx->rdpei, cmd.touchID, cmd.touchX, cmd.touchY, nullptr);
                }
                break;
            case DuoInputKind::TouchEnd:
                if (ctx->rdpei && ctx->rdpei->TouchEnd) {
                    ctx->rdpei->TouchEnd(ctx->rdpei, cmd.touchID, cmd.touchX, cmd.touchY, nullptr);
                }
                break;
        }
    }
}

- (void)connectWithOptions:(DuoRDPConnectionOptions *)options {
    [self disconnect];
    const uint64_t nextGen = _sessionGeneration.fetch_add(1) + 1;
    {
        std::lock_guard<std::mutex> lock(_inputMutex);
        _inputQueue.clear();
        if (_inputEvent) ResetEvent(_inputEvent);
    }
    self.currentOptions = options;
    _running.store(true);

    self.workerThread = [[NSThread alloc] initWithTarget:self
                                                selector:@selector(sessionThreadMainWithGeneration:)
                                                  object:@(nextGen)];
    self.workerThread.name = @"com.remotectrl.freerdp.session";
    self.workerThread.qualityOfService = NSQualityOfServiceUserInteractive;
    [self.workerThread start];
}

- (void)disconnect {
    _sessionGeneration.fetch_add(1);
    _running.store(false);
    _connected.store(false);
    if (_inputEvent) SetEvent(_inputEvent);
    std::lock_guard<std::mutex> lock(_instanceMutex);
    if (_instance && _instance->context) {
        freerdp_abort_connect_context(_instance->context);
    }
}

- (void)sessionThreadMainWithGeneration:(NSNumber *)generationNumber {
    @autoreleasepool {
        const uint64_t myGen = generationNumber.unsignedLongLongValue;
        DuoRDPConnectionOptions *opts = self.currentOptions;
        if (!opts || _sessionGeneration.load() != myGen) return;

        duo_init_freerdp_once();
        duo_clear_last_wlog_error();
        {
            std::lock_guard<std::mutex> lock(gLastWLogErrorMutex);
            gActiveLogBridge = self;
        }

        uint32_t safeW = std::max<uint32_t>(640, std::min<uint32_t>(3840, opts.desktopWidth)) & ~3u;
        uint32_t safeH = std::max<uint32_t>(480, std::min<uint32_t>(2400, opts.desktopHeight)) & ~3u;
        uint32_t safeScale = opts.desktopScaleFactor >= 100 ? std::min<uint32_t>(200, opts.desktopScaleFactor) : 150;

        [self emitLog:@"INFO" message:[NSString stringWithFormat:@"Connecting to %@:%u (%ux%u @%u%%, %@)",
                                       opts.hostname, opts.port, safeW, safeH, safeScale,
                                       opts.transportMode == DuoRDPTransportModeAutoUDP ? @"UDP+TCP" : @"TCP"]];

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
        {
            std::lock_guard<std::mutex> lock(_instanceMutex);
            if (_sessionGeneration.load() != myGen) {
                freerdp_context_free(instance);
                freerdp_free(instance);
                return;
            }
            _instance = instance;
        }

        rdpSettings *settings = instance->context->settings;

        NSString *cacheDir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject
                              stringByAppendingPathComponent:@"freerdp"];
        if (cacheDir.length > 0) {
            [[NSFileManager defaultManager] createDirectoryAtPath:cacheDir withIntermediateDirectories:YES attributes:nil error:nil];
            freerdp_settings_set_string(settings, FreeRDP_ConfigPath, cacheDir.UTF8String);
        }
        freerdp_settings_set_string(settings, FreeRDP_HomePath, NSHomeDirectory().UTF8String);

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
        freerdp_settings_set_uint32(settings, FreeRDP_DesktopScaleFactor, safeScale);
        freerdp_settings_set_uint32(settings, FreeRDP_DeviceScaleFactor, 100);
        freerdp_settings_set_uint32(settings, FreeRDP_ColorDepth, 32);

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
            const bool isCurrent = (_sessionGeneration.load() == myGen);
            if (isCurrent) {
                [self emitLog:@"ERROR" message:msg];
            }
            {
                std::lock_guard<std::mutex> lock(_instanceMutex);
                if (_instance == instance) {
                    _instance = nullptr;
                }
            }
            freerdp_context_free(instance);
            freerdp_free(instance);
            if (isCurrent) {
                _running.store(false);
                [self.delegate bridgeDidDisconnectWithError:msg];
            }
            return;
        }

        if (_sessionGeneration.load() != myGen) {
            {
                std::lock_guard<std::mutex> lock(_instanceMutex);
                if (_instance == instance) {
                    _instance = nullptr;
                }
            }
            freerdp_disconnect(instance);
            freerdp_context_free(instance);
            freerdp_free(instance);
            return;
        }

        _connected.store(true);
        NSString *transportDesc = opts.transportMode == DuoRDPTransportModeAutoUDP ? @"UDP/TCP" : @"TCP";
        [self.delegate bridgeDidConnectWithWidth:static_cast<int32_t>(safeW)
                                          height:static_cast<int32_t>(safeH)
                                transportSummary:transportDesc];

        NSString *disconnectReason = nil;
        HANDLE handles[MAXIMUM_WAIT_OBJECTS] = { 0 };

        while (_running.load() && _sessionGeneration.load() == myGen && !freerdp_shall_disconnect_context(instance->context)) {
            // Drain autorelease pool every single iteration so frame/callback ObjC allocations never accumulate!
            @autoreleasepool {
                [self drainInputQueueOnWorkerThread:instance];

                DWORD count = freerdp_get_event_handles(instance->context, handles, MAXIMUM_WAIT_OBJECTS - 1);
                if (count == 0) {
                    disconnectReason = @"事件句柄获取失败";
                    break;
                }
                if (_inputEvent) {
                    handles[count++] = _inputEvent;
                }

                DWORD status = WaitForMultipleObjects(count, handles, FALSE, 50);
                if (status == WAIT_FAILED) {
                    disconnectReason = @"等待网络事件失败";
                    break;
                }

                [self drainInputQueueOnWorkerThread:instance];

                if (!freerdp_check_event_handles(instance->context)) {
                    const UINT32 err = freerdp_get_last_error(instance->context);
                    NSString *detail = duo_take_last_wlog_error();
                    if (err != FREERDP_ERROR_NONE) {
                        disconnectReason = detail.length > 0
                            ? [NSString stringWithFormat:@"会话中断 (0x%08X): %s\n%@", err, freerdp_get_last_error_string(err), detail]
                            : [NSString stringWithFormat:@"会话中断 (0x%08X): %s", err, freerdp_get_last_error_string(err)];
                    } else if (detail.length > 0) {
                        disconnectReason = [NSString stringWithFormat:@"会话中断: %@", detail];
                    } else {
                        disconnectReason = @"远程连接被关闭";
                    }
                    break;
                }
            }
        }

        const bool isCurrent = (_sessionGeneration.load() == myGen);
        if (!disconnectReason && isCurrent && _running.load()) {
            const UINT32 err = freerdp_get_last_error(instance->context);
            if (err != FREERDP_ERROR_NONE) {
                disconnectReason = [NSString stringWithFormat:@"远端断开 (0x%08X): %s", err, freerdp_get_last_error_string(err)];
            } else {
                disconnectReason = @"远端会话已结束";
            }
        }

        {
            std::lock_guard<std::mutex> lock(_instanceMutex);
            if (_instance == instance) {
                _instance = nullptr;
            }
        }
        freerdp_disconnect(instance);
        freerdp_context_free(instance);
        freerdp_free(instance);

        if (isCurrent) {
            _connected.store(false);
            _running.store(false);
            [self.delegate bridgeDidDisconnectWithError:disconnectReason];
        }
    }
}

#pragma mark - Thread-Safe Queued Input & Channel Dispatch

- (void)sendMouseFlags:(uint16_t)flags x:(uint16_t)x y:(uint16_t)y {
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::Mouse;
    cmd.flags = flags;
    cmd.x = x;
    cmd.y = y;
    [self enqueueInputCommand:cmd];
}

- (void)sendExtendedMouseFlags:(uint16_t)flags x:(uint16_t)x y:(uint16_t)y {
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::ExtendedMouse;
    cmd.flags = flags;
    cmd.x = x;
    cmd.y = y;
    [self enqueueInputCommand:cmd];
}

- (void)sendScancode:(uint16_t)scancode isDown:(BOOL)isDown isExtended:(BOOL)isExtended {
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::Scancode;
    cmd.code = scancode;
    cmd.isDown = (isDown == YES);
    cmd.isExtended = (isExtended == YES);
    [self enqueueInputCommand:cmd];
}

- (void)sendUnicodeCodeUnit:(uint16_t)codeUnit isDown:(BOOL)isDown {
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::Unicode;
    cmd.code = codeUnit;
    cmd.isDown = (isDown == YES);
    [self enqueueInputCommand:cmd];
}

- (nullable NSString *)copyLocalClipboardText {
    std::lock_guard<std::mutex> lock(_clipboardMutex);
    return [_localClipboardText copy];
}

- (void)sendClipboardText:(NSString *)text {
    if (!text) return;
    NSString *crlf = [[text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"]
        stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    crlf = [crlf stringByReplacingOccurrencesOfString:@"\n" withString:@"\r\n"];
    {
        std::lock_guard<std::mutex> lock(_clipboardMutex);
        _localClipboardText = [crlf copy];
    }
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::ClipboardText;
    [self enqueueInputCommand:cmd];
}

- (void)requestDesktopResizeWidth:(uint32_t)width height:(uint32_t)height scaleFactor:(uint32_t)scaleFactor {
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::Resize;
    cmd.width = width;
    cmd.height = height;
    cmd.scaleFactor = scaleFactor;
    [self enqueueInputCommand:cmd];
}

- (void)sendTouchBeginWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::TouchBegin;
    cmd.touchID = touchID;
    cmd.touchX = x;
    cmd.touchY = y;
    [self enqueueInputCommand:cmd];
}

- (void)sendTouchUpdateWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::TouchUpdate;
    cmd.touchID = touchID;
    cmd.touchX = x;
    cmd.touchY = y;
    [self enqueueInputCommand:cmd];
}

- (void)sendTouchEndWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {
    DuoInputCommand cmd;
    cmd.kind = DuoInputKind::TouchEnd;
    cmd.touchID = touchID;
    cmd.touchX = x;
    cmd.touchY = y;
    [self enqueueInputCommand:cmd];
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
- (void)sendClipboardText:(NSString *)text { (void)text; }
- (void)sendTouchBeginWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {}
- (void)sendTouchUpdateWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {}
- (void)sendTouchEndWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y {}
@end

#endif
