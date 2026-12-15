import Foundation

/// How a host and an audio unit tell each other what there's no other way
/// to.
///
/// Apple's members are optional; here one that's left out does nothing.
public protocol AUMessageChannel: AnyObject {

    /// Calls the audio unit, which answers.
    func callAudioUnit(_ message: [AnyHashable: Any]) -> [AnyHashable: Any]

    /// What the audio unit calls the host with.
    var callHostBlock: CallHostBlock? { get set }
}

extension AUMessageChannel {

    public func callAudioUnit(_ message: [AnyHashable: Any]) -> [AnyHashable: Any] { [:] }

    public var callHostBlock: CallHostBlock? {
        get { nil }
        set {}
    }
}

/// The channel of an audio unit that has none.
final class AUSilentMessageChannel: AUMessageChannel {}

/// What an app extension is asked with.
///
/// Stands in for Foundation's, which Linux's hasn't: there are no app
/// extensions there.
open class NSExtensionContext: NSObject {

    open var inputItems: [Any] { [] }
}

/// What answers an app extension's request: Foundation's elsewhere.
public protocol NSExtensionRequestHandling: NSObjectProtocol {

    func beginRequest(with context: NSExtensionContext)
}

/// What makes an audio unit that's an app extension.
public protocol AUAudioUnitFactory: NSExtensionRequestHandling {

    func createAudioUnit(with desc: AudioComponentDescription) throws -> AUAudioUnit
}
