// SFFrameSampler - the video's picture, strongly reduced, for whoever measures it (the ambient light:
// SFWebAmbient). Runs on the mpv layer's render queue with its render context current: right after a
// frame is rendered, at most every kSampleInterval, the frame's texture is scaled down on the GPU (a
// blit, then mipmaps: a box filter) to SFFrameSampleWidth x SFFrameSampleHeight and read into a pixel
// buffer object without waiting; a later frame picks the pixels up once the GPU is done. The handler gets
// them on a background queue. Nothing runs while no handler is set - one flag test per frame.
#import <Foundation/Foundation.h>
#import <OpenGL/gl3.h>

enum { SFFrameSampleWidth = 64, SFFrameSampleHeight = 36 };

// rgba: SFFrameSampleWidth x SFFrameSampleHeight pixels, 4 bytes each (R G B A), rows bottom-up
typedef void (^SFFrameSampleHandler)(NSData *rgba);

// nil = no sampling. Any thread; the handler is called on a serial background queue.
void SFFrameSamplerSetHandler(SFFrameSampleHandler handler);

@interface SFFrameSampler : NSObject
// Render queue, the render context current: `tex` (w x h) holds the frame just rendered.
- (void)frameRendered:(GLuint)tex width:(GLint)w height:(GLint)h;
// The render context current: frees the GL objects (before the context goes).
- (void)deleteObjects;
@end
