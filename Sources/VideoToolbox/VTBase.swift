import Foundation

/// A point of whole numbers.
public struct VTInt32Point {

    public var x: Int32

    public var y: Int32

    public init() {
        self.init(x: 0, y: 0)
    }

    public init(x: Int32, y: Int32) {
        self.x = x
        self.y = y
    }
}

/// A size of whole numbers.
public struct VTInt32Size {

    public var width: Int32

    public var height: Int32

    public init() {
        self.init(width: 0, height: 0)
    }

    public init(width: Int32, height: Int32) {
        self.width = width
        self.height = height
    }
}

/// What Swift initializers of C and Objective-C objects go through, so
/// that one can give another object.
public protocol _VTInitTrampoline<T> {

    associatedtype T: AnyObject

    init(referencing: T)
}

/// What's thrown for a status: an `NSError` in `NSOSStatusErrorDomain`.
func statusError(_ status: OSStatus) -> NSError {
    NSError(domain: NSOSStatusErrorDomain, code: Int(status))
}
