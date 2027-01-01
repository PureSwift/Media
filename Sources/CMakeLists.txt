media_add_library(MIDI)

media_add_library(MediaCore)

media_add_library(MovieFile)
target_link_libraries(MovieFile PUBLIC MediaCore)

media_add_library(PixelBuffers)
target_link_libraries(PixelBuffers PUBLIC MediaCore)

media_add_c_module(CFFmpeg libavcodec libavutil)
media_add_c_module(CFFmpegScale libswscale)
media_add_c_module(CFFmpegResample libswresample)
media_add_c_module(CFFmpegFilter libavfilter)
media_add_c_module(CFFmpegFormat libavformat)
# Their headers include CFFmpeg's, for libavutil.
target_link_libraries(CFFmpegResample INTERFACE CFFmpeg)
target_link_libraries(CFFmpegFilter INTERFACE CFFmpeg)

media_add_library(MediaLog)
target_link_libraries(MediaLog PUBLIC CFFmpeg)

media_add_library(VideoCodec)
target_link_libraries(VideoCodec PUBLIC MediaCore PixelBuffers CFFmpeg CFFmpegScale)

media_add_library(AudioCodec)
target_link_libraries(AudioCodec PUBLIC MediaCore CFFmpeg CFFmpegResample CFFmpegFilter)

media_add_library(MediaFiles)
target_link_libraries(MediaFiles PUBLIC MediaCore CFFmpegFormat)

media_add_library(MediaPlayback)
target_link_libraries(MediaPlayback PUBLIC MediaCore MediaFiles VideoCodec AudioCodec)

if(MEDIA_BUILD_SDL)
  media_add_library(MediaSDL)
  target_link_libraries(MediaSDL PUBLIC MediaCore MediaPlayback SDL3Swift)

  # Apple's media frameworks, over the libraries above and Cacao.
  if(MEDIA_BUILD_AVFOUNDATION)
    media_add_library(CoreAudioTypes)
    media_add_library(CoreMIDI)
    target_link_libraries(CoreMIDI PUBLIC MIDI)

    media_add_library(CoreVideo)
    target_link_libraries(CoreVideo PUBLIC MediaCore PixelBuffers)

    media_add_library(CoreMedia)
    target_link_libraries(CoreMedia PUBLIC MediaCore PixelBuffers CoreAudioTypes CoreVideo)

    media_add_library(VideoToolbox)
    target_link_libraries(VideoToolbox PUBLIC MediaCore PixelBuffers VideoCodec CoreVideo CoreMedia)

    media_add_library(AudioToolbox)
    target_link_libraries(AudioToolbox PUBLIC CoreMIDI MediaCore MediaFiles AudioCodec MediaSDL CoreAudioTypes CoreVideo)

    media_add_library(AVFoundation)
    target_link_libraries(AVFoundation PUBLIC
      CoreMedia MediaCore PixelBuffers VideoCodec MediaPlayback MediaSDL CacaoRender)

    media_add_library(AVKit)
    target_link_libraries(AVKit PUBLIC AVFoundation Cacao CacaoRender)
  endif()
endif()
