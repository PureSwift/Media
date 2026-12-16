// What `CMBufferQueue`'s functions give when they fail, and the conditions
// its triggers wait for.

public let kCMBufferQueueError_AllocationFailed: OSStatus = -12760
public let kCMBufferQueueError_BadTriggerDuration: OSStatus = -12765
public let kCMBufferQueueError_CannotModifyQueueFromTriggerCallback: OSStatus = -12766
public let kCMBufferQueueError_EnqueueAfterEndOfData: OSStatus = -12763
public let kCMBufferQueueError_InvalidBuffer: OSStatus = -12769
public let kCMBufferQueueError_InvalidCMBufferCallbacksStruct: OSStatus = -12762
public let kCMBufferQueueError_InvalidTriggerCondition: OSStatus = -12767
public let kCMBufferQueueError_InvalidTriggerToken: OSStatus = -12768
public let kCMBufferQueueError_QueueIsFull: OSStatus = -12764
public let kCMBufferQueueError_RequiredParameterMissing: OSStatus = -12761

public let kCMBufferQueueTrigger_WhenBufferCountBecomesGreaterThan: CMBufferQueueTriggerCondition = 11
public let kCMBufferQueueTrigger_WhenBufferCountBecomesLessThan: CMBufferQueueTriggerCondition = 10
public let kCMBufferQueueTrigger_WhenDataBecomesReady: CMBufferQueueTriggerCondition = 7
public let kCMBufferQueueTrigger_WhenDurationBecomesGreaterThan: CMBufferQueueTriggerCondition = 3
public let kCMBufferQueueTrigger_WhenDurationBecomesGreaterThanOrEqualTo: CMBufferQueueTriggerCondition = 4
public let kCMBufferQueueTrigger_WhenDurationBecomesGreaterThanOrEqualToAndBufferCountBecomesGreaterThan: CMBufferQueueTriggerCondition = 12
public let kCMBufferQueueTrigger_WhenDurationBecomesLessThan: CMBufferQueueTriggerCondition = 1
public let kCMBufferQueueTrigger_WhenDurationBecomesLessThanOrEqualTo: CMBufferQueueTriggerCondition = 2
public let kCMBufferQueueTrigger_WhenEndOfDataReached: CMBufferQueueTriggerCondition = 8
public let kCMBufferQueueTrigger_WhenMaxPresentationTimeStampChanges: CMBufferQueueTriggerCondition = 6
public let kCMBufferQueueTrigger_WhenMinPresentationTimeStampChanges: CMBufferQueueTriggerCondition = 5
public let kCMBufferQueueTrigger_WhenReset: CMBufferQueueTriggerCondition = 9
