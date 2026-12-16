// What `CMMemoryPool`'s functions give when they fail, and its option.

public let kCMMemoryPoolError_AllocationFailed: OSStatus = -15490
public let kCMMemoryPoolError_InvalidParameter: OSStatus = -15491

public nonisolated(unsafe) let kCMMemoryPoolOption_AgeOutPeriod: CFString = "FigMemoryPool_AgeOutPeriod"
