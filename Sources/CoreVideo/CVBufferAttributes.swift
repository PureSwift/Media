import Foundation

// The attributes' first names, in macOS 26, which are types of their own.

extension CVBuffer {

    /// `CVPixelBufferCreationAttributes`, as it was first named.
    @available(*, deprecated, renamed: "CVPixelBufferCreationAttributes")
    public struct CreationAttributes: Sendable, Equatable {

        public enum Backing: Sendable, Equatable {

            case memory
            case ioSurface
            case ioSurfaceWithProperties([String: any Sendable])

            init(_ value: CVPixelBufferCreationAttributes.Backing) {
                self =
                    switch value {
                    case .memory: .memory
                    case .ioSurface: .ioSurface
                    case .ioSurfaceWithProperties(let properties): .ioSurfaceWithProperties(properties)
                    }
            }

            var value: CVPixelBufferCreationAttributes.Backing {
                switch self {
                case .memory: .memory
                case .ioSurface: .ioSurface
                case .ioSurfaceWithProperties(let properties): .ioSurfaceWithProperties(properties)
                }
            }

            public static func == (lhs: Backing, rhs: Backing) -> Bool { lhs.value == rhs.value }
        }

        var value: CVPixelBufferCreationAttributes

        public var pixelFormatType: CVPixelFormatType {
            get { value.pixelFormatType }
            set { value.pixelFormatType = newValue }
        }

        public var size: CVImageSize {
            get { value.size }
            set { value.size = newValue }
        }

        public var backing: Backing {
            get { Backing(value.backing) }
            set { value.backing = newValue.value }
        }

        public var compatibility: CVPixelFormatDescription.Compatibility {
            get { value.compatibility }
            set { value.compatibility = newValue }
        }

        public var planeAlignment: Int? {
            get { value.planeAlignment }
            set { value.planeAlignment = newValue }
        }

        public var bytesPerRowAlignment: Int? {
            get { value.bytesPerRowAlignment }
            set { value.bytesPerRowAlignment = newValue }
        }

        public var extendedPixels: CVPixelBufferPadding? {
            get { value.extendedPixels }
            set { value.extendedPixels = newValue }
        }

        public init(
            pixelFormatType: CVPixelFormatType, size: CVImageSize, compatibility: CVPixelFormatDescription.Compatibility = [],
            bytesPerRowAlignment: Int? = nil, planeAlignment: Int? = nil, extendedPixels: CVPixelBufferPadding? = nil
        ) {
            value = CVPixelBufferCreationAttributes(
                pixelFormatType: pixelFormatType, size: size, compatibility: compatibility, bytesPerRowAlignment: bytesPerRowAlignment,
                planeAlignment: planeAlignment, extendedPixels: extendedPixels)
        }

        /// Nil for attributes without a size or a format.
        public init?(_ attributes: Attributes) {
            guard let value = CVPixelBufferCreationAttributes(attributes.value) else { return nil }
            self.value = value
        }
    }

    /// `CVPixelBufferAttributes`, as it was first named.
    @available(*, deprecated, renamed: "CVPixelBufferAttributes")
    @dynamicMemberLookup
    public struct Attributes: Sendable {

        var value: CVPixelBufferAttributes

        public var rawAttributes: [String: any Sendable] { value.rawAttributes }

        public init(rawAttributes: [String: any Sendable]) {
            value = CVPixelBufferAttributes(rawAttributes: rawAttributes)
        }

        public init(_ attributes: CreationAttributes) {
            value = CVPixelBufferAttributes(attributes.value)
        }

        public init(
            pixelFormatTypes: [CVPixelFormatType]? = nil, size: CVImageSize? = nil, compatibility: CVPixelFormatDescription.Compatibility = [],
            bytesPerRowAlignment: Int? = nil, planeAlignment: Int? = nil, extendedPixels: CVPixelBufferPadding? = nil
        ) {
            value = CVPixelBufferAttributes(
                pixelFormatTypes: pixelFormatTypes, size: size, compatibility: compatibility, bytesPerRowAlignment: bytesPerRowAlignment,
                planeAlignment: planeAlignment, extendedPixels: extendedPixels)
        }

        /// Attributes that meet all of these; nil if none can.
        public init?(merging values: [Attributes]) {
            guard let value = CVPixelBufferAttributes(merging: values.map(\.value)) else { return nil }
            self.value = value
        }

        public var pixelFormatTypes: [CVPixelFormatType]? {
            get { value.pixelFormatTypes }
            set { value.pixelFormatTypes = newValue }
        }

        public subscript(dynamicMember keyPath: WritableKeyPath<CreationAttributes, CVPixelFormatType>) -> CVPixelFormatType? {
            get { value[dynamicMember: \.pixelFormatType] }
            set { value[dynamicMember: \.pixelFormatType] = newValue }
        }

        public subscript(dynamicMember keyPath: WritableKeyPath<CreationAttributes, CVImageSize>) -> CVImageSize? {
            get { value[dynamicMember: \.size] }
            set { value[dynamicMember: \.size] = newValue }
        }

        public subscript(dynamicMember keyPath: WritableKeyPath<CreationAttributes, CreationAttributes.Backing>) -> CreationAttributes.Backing {
            get { CreationAttributes.Backing(value[dynamicMember: \.backing]) }
            set { value[dynamicMember: \.backing] = newValue.value }
        }

        public subscript(
            dynamicMember keyPath: WritableKeyPath<CreationAttributes, CVPixelFormatDescription.Compatibility>
        ) -> CVPixelFormatDescription.Compatibility {
            get { value[dynamicMember: \.compatibility] }
            set { value[dynamicMember: \.compatibility] = newValue }
        }

        public subscript(dynamicMember keyPath: WritableKeyPath<CreationAttributes, CVPixelBufferPadding?>) -> CVPixelBufferPadding? {
            get { value[dynamicMember: \.extendedPixels] }
            set { value[dynamicMember: \.extendedPixels] = newValue }
        }

        public subscript(dynamicMember keyPath: WritableKeyPath<CreationAttributes, CVPixelFormatDescription?>) -> CVPixelFormatDescription? {
            get { nil }
            set {}
        }

        public subscript(dynamicMember keyPath: WritableKeyPath<CreationAttributes, Int?>) -> Int? {
            get { keyPath == \.planeAlignment ? value[dynamicMember: \.planeAlignment] : value[dynamicMember: \.bytesPerRowAlignment] }
            set {
                if keyPath == \.planeAlignment {
                    value[dynamicMember: \.planeAlignment] = newValue
                } else {
                    value[dynamicMember: \.bytesPerRowAlignment] = newValue
                }
            }
        }

        public subscript(dynamicMember keyPath: WritableKeyPath<CreationAttributes, Bool>) -> Bool? {
            get { nil }
            set {}
        }
    }
}
