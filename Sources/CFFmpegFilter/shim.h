// FFmpeg's libavfilter, as Media's audio codecs use it: a graph that plays
// PCM faster or slower without changing its pitch, with the atempo filter.

#ifndef CFFMPEG_FILTER_SHIM_H
#define CFFMPEG_FILTER_SHIM_H

// CFFmpeg's header first, so libavutil's declarations belong to its
// module: included here as well, they'd belong to whichever module a
// compile of several Swift files loads first, and files importing only
// CFFmpeg couldn't find them.
#include "../CFFmpeg/shim.h"
#include <libavfilter/avfilter.h>
#include <libavfilter/buffersink.h>
#include <libavfilter/buffersrc.h>
#include <libavutil/channel_layout.h>
#include <libavutil/error.h>
#include <libavutil/frame.h>
#include <libavutil/mem.h>
#include <libavutil/samplefmt.h>
#include <stdio.h>
#include <string.h>

/// A graph from a buffer of interleaved 32-bit float PCM, through atempo,
/// to a sink, and the frame last taken from the sink.
typedef struct CFFmpegTempo {
    AVFilterGraph *graph;
    AVFilterContext *source;
    AVFilterContext *sink;
    AVFrame *frame;
    int sampleRate;
    int channels;
    /// Frames given so far: the next frame's time.
    int64_t given;
} CFFmpegTempo;

static inline void cffmpeg_tempo_free(CFFmpegTempo *tempo) {
    if (!tempo) return;
    av_frame_free(&tempo->frame);
    avfilter_graph_free(&tempo->graph);
    av_free(tempo);
}

/// A graph that makes PCM last `1 / rate` as long. One atempo is given a
/// rate from a half to twice, which it blends; rates beyond go through
/// several. NULL, with the error in
/// `error`, where it can't be made.
static inline CFFmpegTempo *cffmpeg_tempo_create(int sampleRate, int channels, double rate, int *error) {
    CFFmpegTempo *tempo = av_mallocz(sizeof(CFFmpegTempo));
    int result = AVERROR(ENOMEM);
    if (!tempo) goto failed;
    tempo->sampleRate = sampleRate;
    tempo->channels = channels;
    tempo->graph = avfilter_graph_alloc();
    tempo->frame = av_frame_alloc();
    if (!tempo->graph || !tempo->frame) goto failed;

    AVChannelLayout layout = {0};
    char description[64];
    char arguments[256];
    av_channel_layout_default(&layout, channels);
    result = av_channel_layout_describe(&layout, description, sizeof(description));
    av_channel_layout_uninit(&layout);
    if (result < 0) goto failed;
    snprintf(arguments, sizeof(arguments), "time_base=1/%d:sample_rate=%d:sample_fmt=flt:channel_layout=%s",
             sampleRate, sampleRate, description);
    result = avfilter_graph_create_filter(&tempo->source, avfilter_get_by_name("abuffer"), "in", arguments, NULL, tempo->graph);
    if (result < 0) goto failed;

    AVFilterContext *last = tempo->source;
    double left = rate;
    for (int index = 0; index < 8; index++) {
        double step = left < 0.5 ? 0.5 : (left > 2.0 ? 2.0 : left);
        AVFilterContext *filter = NULL;
        snprintf(arguments, sizeof(arguments), "tempo=%.6f", step);
        result = avfilter_graph_create_filter(&filter, avfilter_get_by_name("atempo"), NULL, arguments, NULL, tempo->graph);
        if (result < 0) goto failed;
        result = avfilter_link(last, 0, filter, 0);
        if (result < 0) goto failed;
        last = filter;
        left /= step;
        if (left > 0.999999 && left < 1.000001) break;
    }

    result = avfilter_graph_create_filter(&tempo->sink, avfilter_get_by_name("abuffersink"), "out", NULL, NULL, tempo->graph);
    if (result < 0) goto failed;
    result = avfilter_link(last, 0, tempo->sink, 0);
    if (result < 0) goto failed;
    result = avfilter_graph_config(tempo->graph, NULL);
    if (result < 0) goto failed;
    return tempo;

failed:
    if (error) *error = result;
    cffmpeg_tempo_free(tempo);
    return NULL;
}

/// Gives the graph `frames` frames of interleaved float PCM, or with NULL,
/// the end of the sound, after which what it held back can be taken.
static inline int cffmpeg_tempo_give(CFFmpegTempo *tempo, const float *samples, int frames) {
    if (!samples) return av_buffersrc_add_frame(tempo->source, NULL);
    AVFrame *frame = av_frame_alloc();
    if (!frame) return AVERROR(ENOMEM);
    frame->format = AV_SAMPLE_FMT_FLT;
    frame->nb_samples = frames;
    frame->sample_rate = tempo->sampleRate;
    frame->pts = tempo->given;
    av_channel_layout_default(&frame->ch_layout, tempo->channels);
    int result = av_frame_get_buffer(frame, 0);
    if (result >= 0) {
        memcpy(frame->data[0], samples, (size_t)frames * (size_t)tempo->channels * sizeof(float));
        result = av_buffersrc_add_frame(tempo->source, frame);
    }
    if (result >= 0) tempo->given += frames;
    av_frame_free(&frame);
    return result;
}

/// Takes the next PCM the graph has made: how many frames, at
/// `cffmpeg_tempo_samples` until the next call; 0 when it has none yet, or
/// no more; negative for an error.
static inline int cffmpeg_tempo_take(CFFmpegTempo *tempo) {
    av_frame_unref(tempo->frame);
    int result = av_buffersink_get_frame(tempo->sink, tempo->frame);
    if (result == AVERROR(EAGAIN) || result == AVERROR_EOF) return 0;
    if (result < 0) return result;
    if (tempo->frame->format != AV_SAMPLE_FMT_FLT) return AVERROR(EINVAL);
    return tempo->frame->nb_samples;
}

static inline const float *cffmpeg_tempo_samples(const CFFmpegTempo *tempo) {
    return (const float *)tempo->frame->data[0];
}

#endif
