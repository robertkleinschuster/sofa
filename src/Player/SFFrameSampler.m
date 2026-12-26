#import "SFFrameSampler.h"
#import "SFCore.h"
#import <QuartzCore/QuartzCore.h>
#include <libkern/OSAtomic.h>

static const CFTimeInterval kSampleInterval = 0.25;   // four pictures a second: enough to smooth and to see a cut
static const CFTimeInterval kReadGiveUp = 2;          // a readback the GPU has not finished by then is dropped
// The frame is blitted (bilinear) to kMid, whose mipmaps then average it down: level kLevel is the sample
enum { kMidW = 1024, kMidH = 576, kLevel = 4 };
_Static_assert((kMidW >> kLevel) == SFFrameSampleWidth && (kMidH >> kLevel) == SFFrameSampleHeight, "mip level size");

static SFFrameSampleHandler gHandler;   // guarded by gLock
static OSSpinLock gLock = OS_SPINLOCK_INIT;
static volatile int32_t gActive;

void SFFrameSamplerSetHandler(SFFrameSampleHandler handler) {
    OSSpinLockLock(&gLock);
    gHandler = [handler copy];
    OSSpinLockUnlock(&gLock);
    OSAtomicCompareAndSwap32Barrier(gActive, handler ? 1 : 0, &gActive);
}

static dispatch_queue_t DeliveryQueue(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("sofa.frame-sample", DISPATCH_QUEUE_SERIAL); });
    return q;
}

@implementation SFFrameSampler {
    GLuint _srcFbo, _midTex, _midFbo, _smallFbo, _pbo;
    GLsync _fence;               // the readback into _pbo is complete after this
    CFTimeInterval _last, _fenceAt;
}

- (BOOL)setUp {
    if (_pbo) return YES;
    GLint prevTex = 0;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &prevTex);
    glGenTextures(1, &_midTex);
    glBindTexture(GL_TEXTURE_2D, _midTex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, kMidW, kMidH, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, kLevel);
    glGenerateMipmap(GL_TEXTURE_2D);   // the levels exist before one is attached
    glBindTexture(GL_TEXTURE_2D, (GLuint)prevTex);
    glGenFramebuffers(1, &_srcFbo);
    glGenFramebuffers(1, &_midFbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _midFbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, _midTex, 0);
    BOOL ok = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    glGenFramebuffers(1, &_smallFbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _smallFbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, _midTex, kLevel);
    ok = ok && glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glGenBuffers(1, &_pbo);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, _pbo);
    glBufferData(GL_PIXEL_PACK_BUFFER, SFFrameSampleWidth * SFFrameSampleHeight * 4, NULL, GL_STREAM_READ);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    if (!ok) { SFLog(@"ambient: frame sampler's framebuffers incomplete - no sampling"); [self deleteObjects]; }
    return ok;
}

- (void)deleteObjects {
    if (_fence) { glDeleteSync(_fence); _fence = NULL; }
    if (_pbo) glDeleteBuffers(1, &_pbo);
    if (_srcFbo) glDeleteFramebuffers(1, &_srcFbo);
    if (_midFbo) glDeleteFramebuffers(1, &_midFbo);
    if (_smallFbo) glDeleteFramebuffers(1, &_smallFbo);
    if (_midTex) glDeleteTextures(1, &_midTex);
    _pbo = _srcFbo = _midFbo = _smallFbo = _midTex = 0;
}

// A finished readback: its pixels to the handler. Never waits for the GPU.
- (void)collect:(CFTimeInterval)now {
    if (!_fence) return;
    GLenum r = glClientWaitSync(_fence, 0, 0);
    if (r != GL_ALREADY_SIGNALED && r != GL_CONDITION_SATISFIED) {
        if (r == GL_TIMEOUT_EXPIRED && now - _fenceAt < kReadGiveUp) return;
        glDeleteSync(_fence); _fence = NULL;   // failed or stuck: the next sample starts anew
        return;
    }
    glDeleteSync(_fence); _fence = NULL;
    OSSpinLockLock(&gLock);
    SFFrameSampleHandler h = gHandler;
    OSSpinLockUnlock(&gLock);
    if (!h) return;
    const GLsizeiptr n = SFFrameSampleWidth * SFFrameSampleHeight * 4;
    glBindBuffer(GL_PIXEL_PACK_BUFFER, _pbo);
    void *p = glMapBufferRange(GL_PIXEL_PACK_BUFFER, 0, n, GL_MAP_READ_BIT);
    NSData *px = p ? [NSData dataWithBytes:p length:(NSUInteger)n] : nil;
    if (p) glUnmapBuffer(GL_PIXEL_PACK_BUFFER);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    if (px) dispatch_async(DeliveryQueue(), ^{ h(px); });
}

- (void)frameRendered:(GLuint)tex width:(GLint)w height:(GLint)h {
    if (!gActive && !_fence) return;
    CFTimeInterval now = CACurrentMediaTime();
    [self collect:now];
    if (!gActive || _fence || now - _last < kSampleInterval || w <= 0 || h <= 0 || ![self setUp]) return;
    _last = now;
    // the GL state mpv and the layer rely on is put back: framebuffers 0, the bound texture, no pack buffer
    GLint prevTex = 0;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &prevTex);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, _srcFbo);
    glFramebufferTexture2D(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, _midFbo);
    glBlitFramebuffer(0, 0, w, h, 0, 0, kMidW, kMidH, GL_COLOR_BUFFER_BIT, GL_LINEAR);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glBindTexture(GL_TEXTURE_2D, _midTex);
    glGenerateMipmap(GL_TEXTURE_2D);
    glBindTexture(GL_TEXTURE_2D, (GLuint)prevTex);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, _smallFbo);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, _pbo);
    glReadPixels(0, 0, SFFrameSampleWidth, SFFrameSampleHeight, GL_RGBA, GL_UNSIGNED_BYTE, (GLvoid *)0);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    // detach the frame: the layer's double buffer may resize its texture
    glBindFramebuffer(GL_READ_FRAMEBUFFER, _srcFbo);
    glFramebufferTexture2D(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, 0, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    _fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
    _fenceAt = now;
}
@end
