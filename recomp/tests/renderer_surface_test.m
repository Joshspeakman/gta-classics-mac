// Texture-backed targets must not expose uninitialized padding to screen-effect filters. Plain textures aren't cleared.
#import "../../src/renderer/renderer.m"
#include <assert.h>

// Capture render-pass descriptors even on a host without access to a Metal device.
@interface SurfaceTexture : NSObject
@property(nonatomic, strong) MTLTextureDescriptor *descriptor;
@end
@implementation SurfaceTexture
- (MTLTextureType)textureType { return self.descriptor.textureType; }
- (MTLPixelFormat)pixelFormat { return self.descriptor.pixelFormat; }
- (NSUInteger)mipmapLevelCount { return self.descriptor.mipmapLevelCount; }
- (id)newTextureViewWithPixelFormat:(MTLPixelFormat)format textureType:(MTLTextureType)type
                            levels:(NSRange)levels slices:(NSRange)slices { return self; }
@end
@interface SurfaceDevice : NSObject
@end
@implementation SurfaceDevice
- (id)newTextureWithDescriptor:(MTLTextureDescriptor *)descriptor
{
    SurfaceTexture *texture = [SurfaceTexture new]; texture.descriptor = descriptor; return texture;
}
@end
@interface SurfaceCommands : NSObject
@property(nonatomic, strong) NSMutableArray<MTLRenderPassDescriptor *> *passes;
@end
@implementation SurfaceCommands
- (id)commandBuffer { return self; }
- (id)renderCommandEncoderWithDescriptor:(MTLRenderPassDescriptor *)descriptor
{
    [self.passes addObject:descriptor]; return self;
}
- (void)endEncoding {}
@end

static void create_surface(DSRRenderer *r, uint32_t id, uint32_t kind, uint32_t format,
                           uint32_t parent, uint32_t level, uint32_t levels, uint32_t face, uint32_t cube)
{
    uint32_t edge = 32u >> level;
    uint32_t p[] = {id, edge, edge, kind, format, parent, level, levels, face, cube | 2};   /* 2: made as a render target */
    dsr_renderer_exec(r, DSR_SURFACE_CREATE, (const uint8_t *)p, sizeof p);
}
static void command_checks(void)
{
    DSRRenderer *r = calloc(1, sizeof *r);
    SurfaceCommands *commands = [SurfaceCommands new]; commands.passes = [NSMutableArray new];
    r->dev = (id<MTLDevice>)[SurfaceDevice new]; r->q = (id<MTLCommandQueue>)commands;
    create_surface(r, 1, 1, 1, 0, 0, 1, 0, 0); // standalone target: existing initialization stays
    assert(commands.passes.count == 1);
    create_surface(r, 2, 3, 1, 0, 0, 3, 0, 0); // texture-backed target, including its mip levels
    assert(commands.passes.count == 4);
    for (NSUInteger mip = 0; mip < 3; mip++) {
        MTLRenderPassColorAttachmentDescriptor *a = commands.passes[1 + mip].colorAttachments[0];
        assert(a.texture == r->s[2].tex && a.level == mip && a.slice == 0);
    }
    create_surface(r, 3, 3, 1, 2, 1, 0, 0, 0); // an alias must preserve pixels already drawn/uploaded
    assert(commands.passes.count == 4 && r->s[3].tex == r->s[2].tex);
    create_surface(r, 4, 3, 2, 0, 0, 3, 0, 1); // cube faces and mips have independent padding
    assert(commands.passes.count == 22);
    for (NSUInteger face = 0; face < 6; face++) for (NSUInteger mip = 0; mip < 3; mip++) {
        MTLRenderPassColorAttachmentDescriptor *a = commands.passes[4 + face * 3 + mip].colorAttachments[0];
        assert(a.texture == r->s[4].tex && a.level == mip && a.slice == face);
    }
    create_surface(r, 5, 3, 2, 4, 0, 3, 2, 1);
    create_surface(r, 6, 2, 3, 0, 0, 1, 0, 0); // depth is not a color attachment
    assert(commands.passes.count == 22);
    uint32_t plain[] = {7, 32, 32, 3, 1, 0, 0, 3, 0, 0}; // a texture the game fills itself: no passes
    dsr_renderer_exec(r, DSR_SURFACE_CREATE, (const uint8_t *)plain, sizeof plain);
    assert(commands.passes.count == 22 && r->s[7].tex);
    for (MTLRenderPassDescriptor *pass in commands.passes) {
        MTLRenderPassColorAttachmentDescriptor *a = pass.colorAttachments[0];
        assert(a.loadAction == MTLLoadActionClear && a.storeAction == MTLStoreActionStore);
        assert(a.clearColor.red == 0 && a.clearColor.green == 0 && a.clearColor.blue == 0 && a.clearColor.alpha == 1);
    }
    puts("Surface initialization: textures, mips, cube faces, aliases and depth command checks passed");
}

// Start new color allocations magenta so a driver returning zeroed memory cannot hide the regression.
@interface PoisonDevice : NSProxy
@property(nonatomic, strong) id<MTLDevice> real;
@end
@implementation PoisonDevice
- (NSMethodSignature *)methodSignatureForSelector:(SEL)s { return [(id)self.real methodSignatureForSelector:s]; }
- (void)forwardInvocation:(NSInvocation *)i { [i invokeWithTarget:self.real]; }
- (id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)descriptor
{
    id<MTLTexture> texture = [self.real newTextureWithDescriptor:descriptor];
    if (descriptor.pixelFormat == MTLPixelFormatBGRA8Unorm && descriptor.sampleCount == 1 &&
        (descriptor.usage & MTLTextureUsageRenderTarget)) {
        id<MTLCommandQueue> queue = [self.real newCommandQueue]; id<MTLCommandBuffer> cb = [queue commandBuffer];
        NSUInteger slices = texture.textureType == MTLTextureTypeCube ? 6 : 1;
        for (NSUInteger slice = 0; slice < slices; slice++) for (NSUInteger mip = 0; mip < texture.mipmapLevelCount; mip++) {
            MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor renderPassDescriptor];
            p.colorAttachments[0].texture = texture; p.colorAttachments[0].slice = slice; p.colorAttachments[0].level = mip;
            p.colorAttachments[0].loadAction = MTLLoadActionClear; p.colorAttachments[0].storeAction = MTLStoreActionStore;
            p.colorAttachments[0].clearColor = MTLClearColorMake(1, 0, 1, 1);
            [[cb renderCommandEncoderWithDescriptor:p] endEncoding];
        }
        [cb commit]; [cb waitUntilCompleted]; assert(!cb.error);
    }
    return texture;
}
@end
static uint32_t pixel(DSRRenderer *r, uint32_t surface_id, NSUInteger slice, NSUInteger mip, NSUInteger x, NSUInteger y)
{
    dsr_renderer_flush(r, 1); assert(!r->last_cb.error);
    id<MTLBuffer> out = [r->dev newBufferWithLength:256 options:MTLResourceStorageModeShared];
    id<MTLCommandBuffer> cb = [r->q commandBuffer]; id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
    [blit copyFromTexture:r->s[surface_id].tex sourceSlice:slice sourceLevel:mip sourceOrigin:MTLOriginMake(x, y, 0)
               sourceSize:MTLSizeMake(1, 1, 1) toBuffer:out destinationOffset:0 destinationBytesPerRow:256 destinationBytesPerImage:256];
    [blit endEncoding]; [cb commit]; [cb waitUntilCompleted]; assert(!cb.error);
    return *(uint32_t *)out.contents;
}
static void gpu_checks(id<MTLDevice> device)
{
    PoisonDevice *poison = [PoisonDevice alloc]; poison.real = device;
    DSRRenderer *r = dsr_renderer_create((id<MTLDevice>)poison);
    create_surface(r, 1, 3, 1, 0, 0, 3, 0, 0);
    create_surface(r, 2, 3, 2, 0, 0, 3, 0, 1);
    for (NSUInteger mip = 0; mip < 3; mip++) {
        NSUInteger edge = (32u >> mip) - 1;
        assert(pixel(r, 1, 0, mip, edge, 0) == 0xff000000u);
        assert(pixel(r, 1, 0, mip, 0, edge) == 0xff000000u);
        for (NSUInteger face = 0; face < 6; face++) assert(pixel(r, 2, face, mip, edge, edge) == 0xff000000u);
    }
    // A partial effect image leaves defined padding; making a mip alias must preserve that image.
    uint32_t upload[6 + 16 * 16] = {1, 0, 0, 16, 16, 16 * 4};
    for (int k = 6; k < 6 + 16 * 16; k++) upload[k] = 0xff00ff00u;
    dsr_renderer_exec(r, DSR_SURFACE_UPLOAD, (const uint8_t *)upload, sizeof upload);
    create_surface(r, 3, 3, 1, 1, 1, 0, 0, 0);
    assert(pixel(r, 1, 0, 0, 15, 15) == 0xff00ff00u);
    assert(pixel(r, 1, 0, 0, 16, 15) == 0xff000000u);
    assert(pixel(r, 1, 0, 0, 15, 16) == 0xff000000u);
    puts("Surface initialization: poisoned GPU allocations, edge pixels and partial-image padding passed");
}
int main(void)
{
    @autoreleasepool {
        command_checks();
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device) gpu_checks(device);
        else puts("GPU pixel checks skipped: no accessible Metal device");
    }
    return 0;
}
