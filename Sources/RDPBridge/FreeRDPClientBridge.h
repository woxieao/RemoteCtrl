#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, DuoRDPCodecMode) {
    DuoRDPCodecModeAVC444 = 0,
    DuoRDPCodecModeAVC420 = 1,
    DuoRDPCodecModeRemoteFX = 2
};

typedef NS_ENUM(NSInteger, DuoRDPTransportMode) {
    DuoRDPTransportModeAutoUDP = 0,
    DuoRDPTransportModeTCPOnly = 1
};

@interface DuoRDPConnectionOptions : NSObject
@property (nonatomic, copy) NSString *hostname;
@property (nonatomic, assign) uint16_t port;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *password;
@property (nonatomic, copy) NSString *domain;
@property (nonatomic, assign) uint32_t desktopWidth;
@property (nonatomic, assign) uint32_t desktopHeight;
@property (nonatomic, assign) uint32_t desktopScaleFactor;
@property (nonatomic, assign) DuoRDPCodecMode codecMode;
@property (nonatomic, assign) DuoRDPTransportMode transportMode;
@property (nonatomic, assign) BOOL enableClipboard;
@property (nonatomic, assign) BOOL enableMultiTouch;
@end

@protocol FreeRDPClientBridgeDelegate <NSObject>
- (void)bridgeDidConnectWithWidth:(int32_t)width height:(int32_t)height transportSummary:(NSString *)transportSummary;
- (void)bridgeDidReadyDynamicDisplay;
- (void)bridgeDidDisconnectWithError:(nullable NSString *)errorMessage;
- (void)bridgeDidReceiveFrameBGRA:(NSData *)bgraData
                            width:(int32_t)width
                           height:(int32_t)height
                           stride:(int32_t)stride
                        dirtyRect:(CGRect)dirtyRect;
- (void)bridgeDidUpdatePointerRGBA:(nullable NSData *)rgbaData
                             width:(int32_t)width
                            height:(int32_t)height
                           hotspot:(CGPoint)hotspot
                            isNull:(BOOL)isNull
                         isDefault:(BOOL)isDefault;
- (void)bridgeDidMovePointerToX:(int32_t)x y:(int32_t)y;
- (void)bridgeDidReceiveClipboardText:(NSString *)text;
- (BOOL)bridgeShouldTrustCertificateHost:(NSString *)host
                                    port:(uint16_t)port
                              commonName:(NSString *)commonName
                             fingerprint:(NSString *)fingerprint
                              isMismatch:(BOOL)isMismatch;
- (void)bridgeDidLogLevel:(NSString *)level message:(NSString *)message;
@end

@interface FreeRDPClientBridge : NSObject

@property (nonatomic, weak, nullable) id<FreeRDPClientBridgeDelegate> delegate;
@property (nonatomic, readonly, getter=isConnected) BOOL connected;

- (void)connectWithOptions:(DuoRDPConnectionOptions *)options;
- (void)disconnect;

// Input APIs
- (void)sendMouseFlags:(uint16_t)flags x:(uint16_t)x y:(uint16_t)y;
- (void)sendExtendedMouseFlags:(uint16_t)flags x:(uint16_t)x y:(uint16_t)y;
- (void)sendScancode:(uint16_t)scancode isDown:(BOOL)isDown isExtended:(BOOL)isExtended;
- (void)sendUnicodeCodeUnit:(uint16_t)codeUnit isDown:(BOOL)isDown;

// Display control (DISP)
- (void)requestDesktopResizeWidth:(uint32_t)width height:(uint32_t)height scaleFactor:(uint32_t)scaleFactor;

// Clipboard sync (MS-RDPECLIP / CLIPRDR)
- (void)sendClipboardText:(NSString *)text;

// Native multi-touch (MS-RDPEI)
- (void)sendTouchBeginWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y;
- (void)sendTouchUpdateWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y;
- (void)sendTouchEndWithID:(int32_t)touchID x:(int32_t)x y:(int32_t)y;

@end

NS_ASSUME_NONNULL_END
