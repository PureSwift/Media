// The types of Apple's AudioFormat.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public enum AudioPanningMode: UInt32, Sendable {
    case panningMode_SoundField = 3
    case panningMode_VectorBasedPanning = 4
}

public struct AudioPanningInfo: @unchecked Sendable {

    public var mPanningMode: AudioPanningMode

    public var mCoordinateFlags: UInt32

    public var mCoordinates: (Float32, Float32, Float32)

    public var mGainScale: Float32

    public var mOutputChannelMap: UnsafePointer<AudioChannelLayout>

    public init(
        mPanningMode: AudioPanningMode,
        mCoordinateFlags: UInt32,
        mCoordinates: (Float32, Float32, Float32),
        mGainScale: Float32,
        mOutputChannelMap: UnsafePointer<AudioChannelLayout>
    ) {
        self.mPanningMode = mPanningMode
        self.mCoordinateFlags = mCoordinateFlags
        self.mCoordinates = mCoordinates
        self.mGainScale = mGainScale
        self.mOutputChannelMap = mOutputChannelMap
    }
}

public enum AudioBalanceFadeType: UInt32, Sendable {
    case maxUnityGain = 0
    case equalPower = 1
}

public struct AudioBalanceFade: @unchecked Sendable {

    public var mLeftRightBalance: Float32

    public var mBackFrontFade: Float32

    public var mType: AudioBalanceFadeType

    public var mChannelLayout: UnsafePointer<AudioChannelLayout>

    public init(
        mLeftRightBalance: Float32,
        mBackFrontFade: Float32,
        mType: AudioBalanceFadeType,
        mChannelLayout: UnsafePointer<AudioChannelLayout>
    ) {
        self.mLeftRightBalance = mLeftRightBalance
        self.mBackFrontFade = mBackFrontFade
        self.mType = mType
        self.mChannelLayout = mChannelLayout
    }
}

public struct ExtendedAudioFormatInfo: @unchecked Sendable {

    public var mASBD: AudioStreamBasicDescription

    public var mMagicCookie: UnsafeRawPointer?

    public var mMagicCookieSize: UInt32

    public var mClassDescription: AudioClassDescription

    public init() {
        mASBD = AudioStreamBasicDescription()
        mMagicCookie = nil
        mMagicCookieSize = 0
        mClassDescription = AudioClassDescription()
    }

    public init(
        mASBD: AudioStreamBasicDescription,
        mMagicCookie: UnsafeRawPointer?,
        mMagicCookieSize: UInt32,
        mClassDescription: AudioClassDescription
    ) {
        self.mASBD = mASBD
        self.mMagicCookie = mMagicCookie
        self.mMagicCookieSize = mMagicCookieSize
        self.mClassDescription = mClassDescription
    }
}
