// FFmpeg's libswresample, and libavutil's audio FIFO, as Media's audio
// codecs use them.

#ifndef CFFMPEG_RESAMPLE_SHIM_H
#define CFFMPEG_RESAMPLE_SHIM_H

// CFFmpeg's header first, so libavutil's declarations belong to its
// module: included here as well, they'd belong to whichever module a
// compile of several Swift files loads first, and files importing only
// CFFmpeg couldn't find them.
#include "../CFFmpeg/shim.h"
#include <libavutil/audio_fifo.h>
#include <libswresample/swresample.h>

#endif
