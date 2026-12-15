import Foundation

/// A preset of an audio unit: one of its own, numbered from 0, or one of
/// the user's, whose number is less.
public class AUAudioUnitPreset: NSObject, NSSecureCoding, @unchecked Sendable {

    public static var supportsSecureCoding: Bool { true }

    private let lock = NSLock()
    private var storedNumber = 0
    private var storedName = ""

    public override init() {
        super.init()
    }

    convenience init(number: Int, name: String) {
        self.init()
        self.number = number
        self.name = name
    }

    public required init?(coder: NSCoder) {
        storedNumber = Int(coder.decodeInt64(forKey: "number"))
        storedName = coder.decodeObject(of: NSString.self, forKey: "name") as String? ?? ""
        super.init()
    }

    public func encode(with coder: NSCoder) {
        coder.encode(Int64(number), forKey: "number")
        coder.encode(name as NSString, forKey: "name")
    }

    public var number: Int {
        get { lock.withLock { storedNumber } }
        set { lock.withLock { storedNumber = newValue } }
    }

    public var name: String {
        get { lock.withLock { storedName } }
        set { lock.withLock { storedName = newValue } }
    }
}
