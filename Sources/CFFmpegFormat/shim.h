// FFmpeg's libavformat, as Media's files use it, with what its headers
// give as macros, which Swift doesn't import, as functions.

#ifndef CFFMPEG_FORMAT_SHIM_H
#define CFFMPEG_FORMAT_SHIM_H

#include <errno.h>
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/channel_layout.h>
#include <libavutil/dict.h>
#include <libavutil/error.h>
#include <libavutil/mathematics.h>
#include <libavutil/mem.h>
#include <libavutil/parseutils.h>
#include <libavutil/pixdesc.h>
#include <string.h>

static inline int cffmpeg_format_error_again(void) { return AVERROR(EAGAIN); }

static inline int cffmpeg_format_error_eof(void) { return AVERROR_EOF; }

static inline int64_t cffmpeg_format_no_timestamp(void) { return AV_NOPTS_VALUE; }

static inline int cffmpeg_format_packet_is_key(const AVPacket *packet) { return (packet->flags & AV_PKT_FLAG_KEY) != 0; }

static inline int cffmpeg_format_packet_is_discarded(const AVPacket *packet) { return (packet->flags & AV_PKT_FLAG_DISCARD) != 0; }

static inline void cffmpeg_format_packet_set_key(AVPacket *packet, int key) {
    if (key) {
        packet->flags |= AV_PKT_FLAG_KEY;
    } else {
        packet->flags &= ~AV_PKT_FLAG_KEY;
    }
}

/// AVSEEK_FLAG_BACKWARD: seek to the keyframe at or before the time.
static inline int cffmpeg_format_seek_backward(void) { return AVSEEK_FLAG_BACKWARD; }

/// AVFMT_NOFILE: the container writes no file of its own.
static inline int cffmpeg_format_needs_file(const AVOutputFormat *format) { return (format->flags & AVFMT_NOFILE) == 0; }

/// AVFMT_GLOBALHEADER: the container keeps codecs' parameter sets in its
/// header.
static inline int cffmpeg_format_wants_global_header(const AVOutputFormat *format) { return (format->flags & AVFMT_GLOBALHEADER) != 0; }

/// AVIO_FLAG_WRITE.
static inline int cffmpeg_format_write_flag(void) { return AVIO_FLAG_WRITE; }

/// A packet's palette, of 256 colors, each 0xAARRGGBB, or NULL.
static inline const uint32_t *cffmpeg_format_packet_palette(const AVPacket *packet) {
    size_t size = 0;
    const uint8_t *data = av_packet_get_side_data(packet, AV_PKT_DATA_PALETTE, &size);
    return data && size >= 256 * sizeof(uint32_t) ? (const uint32_t *)data : NULL;
}

/// Gives a packet a palette of 256 colors, each 0xAARRGGBB, black after
/// those given.
static inline int cffmpeg_format_packet_set_palette(AVPacket *packet, const uint32_t *colors, int count) {
    uint32_t *palette = (uint32_t *)av_packet_new_side_data(packet, AV_PKT_DATA_PALETTE, 256 * sizeof(uint32_t));
    if (!palette) return AVERROR(ENOMEM);
    for (int index = 0; index < 256; index++) palette[index] = index < count ? colors[index] : 0xFF000000;
    return 0;
}

static inline int cffmpeg_format_error_io(void) { return AVERROR(EIO); }

static inline int cffmpeg_format_error_no_memory(void) { return AVERROR(ENOMEM); }

/// Whether a seek asks for the size instead, which AVSEEK_SIZE does.
static inline int cffmpeg_format_seek_wants_size(int whence) { return (whence & AVSEEK_SIZE) != 0; }

/// SEEK_SET, SEEK_CUR or SEEK_END, without libavformat's own flags.
static inline int cffmpeg_format_seek_whence(int whence) { return whence & ~(AVSEEK_SIZE | AVSEEK_FORCE); }

/// Whether the file's bytes can be read from anywhere in it.
static inline int cffmpeg_format_is_seekable(const AVIOContext *io) { return (io->seekable & AVIO_SEEKABLE_NORMAL) != 0; }

/// A track's display matrix, nine numbers, or NULL.
static inline const int32_t *cffmpeg_format_display_matrix(const AVCodecParameters *parameters) {
    const AVPacketSideData *data = av_packet_side_data_get(parameters->coded_side_data, parameters->nb_coded_side_data, AV_PKT_DATA_DISPLAYMATRIX);
    return data && data->size >= 9 * sizeof(int32_t) ? (const int32_t *)data->data : NULL;
}

/// Gives a track a display matrix, of nine numbers.
static inline int cffmpeg_format_set_display_matrix(AVCodecParameters *parameters, const int32_t *matrix) {
    AVPacketSideData *data = av_packet_side_data_new(&parameters->coded_side_data, &parameters->nb_coded_side_data,
                                                     AV_PKT_DATA_DISPLAYMATRIX, 9 * sizeof(int32_t), 0);
    if (!data) return AVERROR(ENOMEM);
    memcpy(data->data, matrix, 9 * sizeof(int32_t));
    return 0;
}

/// Adds a chapter to a file to be written, before its header is.
static inline int cffmpeg_format_add_chapter(AVFormatContext *context, int64_t start, int64_t end, AVRational time_base, const char *title) {
    AVChapter **chapters = av_realloc_array(context->chapters, context->nb_chapters + 1, sizeof(*chapters));
    if (!chapters) return AVERROR(ENOMEM);
    context->chapters = chapters;
    AVChapter *chapter = av_mallocz(sizeof(*chapter));
    if (!chapter) return AVERROR(ENOMEM);
    chapter->id = context->nb_chapters + 1;
    chapter->time_base = time_base;
    chapter->start = start;
    chapter->end = end;
    chapters[context->nb_chapters++] = chapter;
    return av_dict_set(&chapter->metadata, "title", title, 0);
}

/// Takes the chapters out of a file to be written.
static inline void cffmpeg_format_remove_chapters(AVFormatContext *context) {
    while (context->nb_chapters > 0) {
        AVChapter *chapter = context->chapters[--context->nb_chapters];
        av_dict_free(&chapter->metadata);
        av_free(chapter);
    }
}

#endif
