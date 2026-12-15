// The numbers ISO/IEC 23091-2 (and H.264, HEVC and QuickTime's colr) give
// color primaries, transfer functions and matrices, as their strings here.

import Synchronization

private struct Strings: @unchecked Sendable {
    var items: [String: NSString] = [:]
}

private let unnamed = Mutex(Strings())

private func string(_ codePoint: Int32, _ known: [Int32: CFString], _ name: String) -> Unmanaged<CFString>? {
    // 0 is reserved and 2 unspecified.
    guard codePoint > 0, codePoint != 2 else { return nil }
    if let string = known[codePoint] { return Unmanaged.passUnretained(string) }
    // One with no name, kept once made, as any constant.
    return Unmanaged.passUnretained(unnamed.withLock { strings in
        let text = "\(name)#\(codePoint)"
        if let string = strings.items[text] { return string }
        strings.items[text] = text as NSString
        return strings.items[text]!
    })
}

private func codePoint(_ string: CFString?, _ known: [(Int32, CFString)], _ name: String) -> Int32 {
    guard let string else { return 2 }
    if let (codePoint, _) = known.first(where: { $0.1 == string }) { return codePoint }
    let text = string as String
    guard text.hasPrefix(name + "#"), let number = Int32(text.dropFirst(name.count + 1)) else { return 2 }
    return number
}

private nonisolated(unsafe) let primaries: [(Int32, CFString)] = [
    (1, kCVImageBufferColorPrimaries_ITU_R_709_2), (5, kCVImageBufferColorPrimaries_EBU_3213), (6, kCVImageBufferColorPrimaries_SMPTE_C),
    (9, kCVImageBufferColorPrimaries_ITU_R_2020), (11, kCVImageBufferColorPrimaries_DCI_P3), (12, kCVImageBufferColorPrimaries_P3_D65),
]

/// The number of a `kCVImageBufferColorPrimaries_…` string; 2, unspecified,
/// for one that has none.
@discardableResult
public func CVColorPrimariesGetIntegerCodePointForString(_ colorPrimariesString: CFString?) -> Int32 {
    codePoint(colorPrimariesString, primaries + [(22, kCVImageBufferColorPrimaries_P22)], "ColorPrimaries")
}

@discardableResult
public func CVColorPrimariesGetStringForIntegerCodePoint(_ colorPrimariesCodePoint: Int32) -> Unmanaged<CFString>? {
    string(colorPrimariesCodePoint, Dictionary(uniqueKeysWithValues: primaries), "ColorPrimaries")
}

private nonisolated(unsafe) let transferFunctions: [(Int32, CFString)] = [
    (1, kCVImageBufferTransferFunction_ITU_R_709_2), (7, kCVImageBufferTransferFunction_SMPTE_240M_1995), (8, kCVImageBufferTransferFunction_Linear),
    (13, kCVImageBufferTransferFunction_sRGB), (16, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ),
    (17, kCVImageBufferTransferFunction_SMPTE_ST_428_1), (18, kCVImageBufferTransferFunction_ITU_R_2100_HLG),
    // Its curve is ITU-R BT.709's.
    (1, kCVImageBufferTransferFunction_ITU_R_2020),
]

@discardableResult
public func CVTransferFunctionGetIntegerCodePointForString(_ transferFunctionString: CFString?) -> Int32 {
    codePoint(transferFunctionString, transferFunctions, "TransferFunction")
}

@discardableResult
public func CVTransferFunctionGetStringForIntegerCodePoint(_ transferFunctionCodePoint: Int32) -> Unmanaged<CFString>? {
    // Those of ITU-R BT.601 and BT.2020 are BT.709's.
    let codePoint = [6, 14, 15].contains(transferFunctionCodePoint) ? 1 : transferFunctionCodePoint
    return string(codePoint, Dictionary(transferFunctions) { first, _ in first }, "TransferFunction")
}

private nonisolated(unsafe) let matrices: [(Int32, CFString)] = [
    (1, kCVImageBufferYCbCrMatrix_ITU_R_709_2), (6, kCVImageBufferYCbCrMatrix_ITU_R_601_4), (7, kCVImageBufferYCbCrMatrix_SMPTE_240M_1995),
    (9, kCVImageBufferYCbCrMatrix_ITU_R_2020), (14, "ITU_R_2100_ICtCp"), (15, "IPT_C2"),
]

@discardableResult
public func CVYCbCrMatrixGetIntegerCodePointForString(_ yCbCrMatrixString: CFString?) -> Int32 {
    codePoint(yCbCrMatrixString, matrices, "YCbCrMatrix")
}

@discardableResult
public func CVYCbCrMatrixGetStringForIntegerCodePoint(_ yCbCrMatrixCodePoint: Int32) -> Unmanaged<CFString>? {
    string(yCbCrMatrixCodePoint, Dictionary(uniqueKeysWithValues: matrices), "YCbCrMatrix")
}
