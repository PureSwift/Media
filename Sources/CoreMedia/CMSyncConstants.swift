// What the functions of clocks and timebases give when they fail, and the
// notifications timebases post.

public let CMTIMEBASE_USE_SOURCE_TERMINOLOGY: Int32 = 1

public let kCMClockError_AllocationFailed: OSStatus = -12747
public let kCMClockError_InvalidParameter: OSStatus = -12746
public let kCMClockError_MissingRequiredParameter: OSStatus = -12745
public let kCMClockError_PreferredStartTimeNotAvailable: OSStatus = -12758
public let kCMClockError_UnsupportedOperation: OSStatus = -12756

public let kCMSyncError_AllocationFailed: OSStatus = -12754
public let kCMSyncError_InvalidParameter: OSStatus = -12753
public let kCMSyncError_MissingRequiredParameter: OSStatus = -12752
public let kCMSyncError_RateMustBeNonZero: OSStatus = -12755

public let kCMTimebaseError_AllocationFailed: OSStatus = -12750
public let kCMTimebaseError_InvalidParameter: OSStatus = -12749
public let kCMTimebaseError_MissingRequiredParameter: OSStatus = -12748
public let kCMTimebaseError_ReadOnly: OSStatus = -12757
public let kCMTimebaseError_TimerIntervalTooShort: OSStatus = -12751

public nonisolated(unsafe) let kCMTimebaseNotification_EffectiveRateChanged: CFString = "CMTimebaseEffectiveRateChanged"
public nonisolated(unsafe) let kCMTimebaseNotification_TimeJumped: CFString = "CMTimebaseTimeJumped"

public nonisolated(unsafe) let kCMTimebaseNotificationKey_EventTime: CFString = "CMTimebaseEventTime"
