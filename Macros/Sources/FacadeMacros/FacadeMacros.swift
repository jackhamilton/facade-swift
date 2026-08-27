import Foundation

public struct PropertyID: Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public enum ProviderError: Error, Sendable {
    case recipientTypeMismatch
    case noProvider(PropertyID)
}

public func _propertyWasProvided<Value>(_ value: Value) -> Bool {
    true
}

public func _propertyWasProvided<Value>(_ value: Value?) -> Bool {
    value != nil
}

public protocol _FacadeResponseValue {
    func _facadeApply(to target: inout Any) -> Set<PropertyID>
}

private func _applyNestedResponseAny(_ value: Any, to target: inout Any) -> Set<PropertyID> {
    if let response = value as? any _FacadeResponseValue {
        return response._facadeApply(to: &target)
    }

    let mirror = Mirror(reflecting: value)
    guard mirror.displayStyle == .optional,
          let child = mirror.children.first?.value
    else {
        return []
    }

    return _applyNestedResponseAny(child, to: &target)
}

public func _applyNestedResponse<Recipient>(
    _ value: Any,
    to target: inout Recipient
) -> Set<PropertyID> {
    var erasedTarget: Any = target
    let loadedFields = _applyNestedResponseAny(value, to: &erasedTarget)
    guard let updatedTarget = erasedTarget as? Recipient else {
        return loadedFields
    }

    target = updatedTarget
    return loadedFields
}

public struct PropertyRegistration<Recipient>: Sendable {
    public let fields: Set<PropertyID>
    public let load: @Sendable (inout Recipient) async throws -> Set<PropertyID>

    public init(
        fields: Set<PropertyID>,
        load: @escaping @Sendable (inout Recipient) async throws -> Set<PropertyID>
    ) {
        self.fields = fields
        self.load = load
    }

    public init(
        field: PropertyID,
        load: @escaping @Sendable (inout Recipient) async throws -> Set<PropertyID>
    ) {
        self.init(fields: [field], load: load)
    }
}

public protocol PropertyProvider<Recipient>: Sendable {
    associatedtype Recipient

    func registrations() -> [PropertyRegistration<Recipient>]
}

public struct AnyPropertyRegistration: Sendable {
    public let recipientType: ObjectIdentifier
    public let fields: Set<PropertyID>
    public let load: @Sendable (inout Any) async throws -> Set<PropertyID>

    public init<Recipient>(_ registration: PropertyRegistration<Recipient>) {
        recipientType = ObjectIdentifier(Recipient.self)
        fields = registration.fields

        load = { value in
            guard var recipient = value as? Recipient else {
                throw ProviderError.recipientTypeMismatch
            }

            let loadedFields = try await registration.load(&recipient)
            value = recipient
            return loadedFields
        }
    }
}

public struct AnyPropertyProvider: Sendable {
    public let recipientType: ObjectIdentifier
    private let makeRegistrations: @Sendable () -> [AnyPropertyRegistration]

    public init<Provider: PropertyProvider>(_ provider: Provider) {
        recipientType = ObjectIdentifier(Provider.Recipient.self)
        makeRegistrations = {
            provider.registrations().map(AnyPropertyRegistration.init)
        }
    }

    public func registrations() -> [AnyPropertyRegistration] {
        makeRegistrations()
    }
}

@attached(member, names: arbitrary)
@attached(extension, conformances: PropertyProvider)
public macro Provider() = #externalMacro(
    module: "FacadeMacrosPlugin",
    type: "ProviderMacro"
)

@attached(peer, names: arbitrary)
public macro Provides(_ fields: AnyKeyPath...) = #externalMacro(
    module: "FacadeMacrosPlugin",
    type: "ProvidesMacro"
)

@attached(member, names: arbitrary)
@attached(extension, conformances: _FacadeResponseValue)
public macro Response() = #externalMacro(
    module: "FacadeMacrosPlugin",
    type: "ResponseMacro"
)

@attached(member, names: arbitrary)
@attached(extension, conformances: _FacadeResponseValue)
public macro Response(for recipient: Any.Type) = #externalMacro(
    module: "FacadeMacrosPlugin",
    type: "ResponseMacro"
)

@attached(peer, names: arbitrary)
public macro Provides(
    _ destination: AnyKeyPath,
    from source: AnyKeyPath
) = #externalMacro(
    module: "FacadeMacrosPlugin",
    type: "ProvidesMacro"
)

@attached(peer, names: arbitrary)
public macro IgnoreProvider() = #externalMacro(
    module: "FacadeMacrosPlugin",
    type: "IgnoreProviderMacro"
)

@attached(member, names: arbitrary)
public macro Facade() = #externalMacro(
    module: "FacadeMacrosPlugin",
    type: "FacadeMacro"
)

@attached(accessor)
public macro NetworkBacked() = #externalMacro(
    module: "FacadeMacrosPlugin",
    type: "NetworkBackedMacro"
)
