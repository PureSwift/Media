// FFmpeg's libswscale, as Media's pixel converter uses it.

#ifndef CFFMPEG_SCALE_SHIM_H
#define CFFMPEG_SCALE_SHIM_H

#include <libswscale/swscale.h>

// `SwsContext` is opaque in FFmpeg 7 and a struct with fields by FFmpeg 9,
// and `SWS_BILINEAR` a macro in one and an enum's case in the other, so
// Swift imports each differently. These take the context as an untyped
// pointer, the same to Swift with either.

/// A context converting between these formats and sizes, bilinear: the one
/// given when it already does, or a new one in its place.
static inline void *cffmpeg_sws_cached_context(void *context,
                                               int sourceWidth, int sourceHeight, enum AVPixelFormat sourceFormat,
                                               int width, int height, enum AVPixelFormat format) {
    return sws_getCachedContext(context, sourceWidth, sourceHeight, sourceFormat,
                                width, height, format, SWS_BILINEAR, NULL, NULL, NULL);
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
