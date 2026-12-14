// FFmpeg's libswscale, as Media's pixel converter uses it.

#ifndef CFFMPEG_SCALE_SHIM_H
#define CFFMPEG_SCALE_SHIM_H

#include <libavutil/opt.h>
#include <libswscale/swscale.h>

// `SwsContext` is opaque in FFmpeg 7 and a struct with fields by FFmpeg 9,
// and `SWS_BILINEAR` a macro in one and an enum's case in the other, so
// Swift imports each differently. These take the context as an untyped
// pointer, the same to Swift with either.

/// A new context converting between these formats, sizes and ranges,
/// bilinear, in place of the one given, which is freed. The ranges are set
/// before the context is, since libswscale chooses then whether it needs
/// to convert, or only copy.
static inline void *cffmpeg_sws_context(void *previous,
                                        int sourceWidth, int sourceHeight, enum AVPixelFormat sourceFormat, int sourceIsFullRange,
                                        int width, int height, enum AVPixelFormat format, int isFullRange) {
    sws_freeContext(previous);
    void *context = sws_alloc_context();
    if (!context) return NULL;
    av_opt_set_int(context, "srcw", sourceWidth, 0);
    av_opt_set_int(context, "srch", sourceHeight, 0);
    av_opt_set_int(context, "src_format", sourceFormat, 0);
    av_opt_set_int(context, "src_range", sourceIsFullRange, 0);
    av_opt_set_int(context, "dstw", width, 0);
    av_opt_set_int(context, "dsth", height, 0);
    av_opt_set_int(context, "dst_format", format, 0);
    av_opt_set_int(context, "dst_range", isFullRange, 0);
    av_opt_set_int(context, "sws_flags", SWS_BILINEAR, 0);
    if (sws_init_context(context, NULL, NULL) < 0) {
        sws_freeContext(context);
        return NULL;
    }
    return context;
}

/// Sets the matrix and range of the source and of the destination, with
/// brightness, contrast and saturation left as they are.
static inline int cffmpeg_sws_set_colorspace(void *context,
                                             const int *sourceCoefficients, int sourceIsFullRange,
                                             const int *coefficients, int isFullRange) {
    return sws_setColorspaceDetails(context, sourceCoefficients, sourceIsFullRange,
                                    coefficients, isFullRange, 0, 1 << 16, 1 << 16);
}

static inline int cffmpeg_sws_scale(void *context,
                                    const uint8_t *const sources[], const int sourceStrides[],
                                    int firstRow, int rowCount,
                                    uint8_t *const destinations[], const int destinationStrides[]) {
    return sws_scale(context, sources, sourceStrides, firstRow, rowCount, destinations, destinationStrides);
}

static inline void cffmpeg_sws_free(void *context) {
    sws_freeContext(context);
}

#endif
