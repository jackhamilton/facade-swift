import Foundation
import SwiftCompilerPlugin
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

private struct ProviderMacroDiagnostic: DiagnosticMessage {
    let message: String

    var diagnosticID: MessageID {
        MessageID(domain: "FacadeMacros", id: message)
    }

    var severity: DiagnosticSeverity { .error }
}

private struct FieldReference {
    let recipient: String
    let property: String
}

private func keyPathComponents(
    from expression: ExprSyntax
) -> (root: String, components: [String])? {
    let literal = expression.trimmedDescription
        .replacingOccurrences(of: " ", with: "")

    guard literal.first == "\\" else { return nil }

    let text = literal.dropFirst()

    let components = text.split(separator: ".")
    guard components.count >= 2 else { return nil }

    return (String(components[0]), components.dropFirst().map(String.init))
}

private func fieldReference(
    from expression: ExprSyntax,
    sourceExpression _: ExprSyntax? = nil
) -> FieldReference? {
    guard let destination = keyPathComponents(from: expression),
          let rawProperty = destination.components.last
    else { return nil }

    let property = rawProperty.hasPrefix("_")
        ? String(rawProperty.dropFirst())
        : rawProperty

    return FieldReference(
        recipient: destination.root,
        property: property
    )
}

private func providesAttributes(
    in attributes: AttributeListSyntax?
) -> [AttributeSyntax] {
    attributes?.compactMap { $0.as(AttributeSyntax.self) }.filter {
        $0.attributeName.trimmedDescription == "Provides"
    } ?? []
}

private func hasAttribute(
    named name: String,
    in attributes: AttributeListSyntax
) -> Bool {
    attributes.contains { element in
        guard let attribute = element.as(AttributeSyntax.self) else { return false }
        return attribute.attributeName.trimmedDescription == name
    }
}

private func hasAttribute(
    named name: String,
    on declaration: some DeclSyntaxProtocol
) -> Bool {
    guard let variable = declaration.as(VariableDeclSyntax.self) else {
        return false
    }

    return variable.attributes.contains { element in
        guard let attribute = element.as(AttributeSyntax.self) else { return false }
        return attribute.attributeName.trimmedDescription == name
    }
}

private func providedFields(
    from attributes: [AttributeSyntax]
) -> [FieldReference] {
    attributes.flatMap { attribute -> [FieldReference] in
        guard let arguments = attribute.arguments?.as(LabeledExprListSyntax.self) else {
            return []
        }

        if let sourceArgument = arguments.first(where: { $0.label?.text == "from" }),
           let destinationArgument = arguments.first(where: { $0.label == nil }) {
            return [fieldReference(
                from: destinationArgument.expression,
                sourceExpression: sourceArgument.expression
            )].compactMap { $0 }
        }

        return arguments.compactMap {
            guard $0.label == nil else { return nil }
            return fieldReference(from: $0.expression)
        }
    }
}

private func functionCallArguments(
    for function: FunctionDeclSyntax
) -> String {
    function.signature.parameterClause.parameters.map { parameter in
        let localName = parameter.secondName?.text ?? parameter.firstName.text
        let label = parameter.firstName.text

        if label == "_" {
            return "user.\(localName)"
        }

        return "\(label): user.\(localName)"
    }.joined(separator: ", ")
}

private func responseType(of function: FunctionDeclSyntax) -> String? {
    function.signature.returnClause?.type.trimmedDescription
}

private func registrationExpression(
    for function: FunctionDeclSyntax,
    responseType: String
) -> String {
    let functionName = function.name.text
    let arguments = functionCallArguments(for: function)

    return """
    PropertyRegistration<\(responseType)._FacadeRecipient>(fields: \(responseType)._facadeProvidedFields) { user in
        let response = try await self.\(functionName)(\(arguments))
        return \(responseType)._apply(response, to: &user)
    }
    """
}

private func registrationsDeclaration(
    for functions: [(FunctionDeclSyntax, String)]
) -> String {
    guard let firstResponseType = functions.first?.1 else { return "" }
    let expressions = functions.map { function, responseType in
        registrationExpression(for: function, responseType: responseType)
    }.joined(separator: ",\n")

    return """
    func registrations() -> [PropertyRegistration<\(firstResponseType)._FacadeRecipient>] {
        [
            \(expressions)
        ]
    }
    """
}

public enum ProvidesMacro: PeerMacro {
    public static func expansion(
        of _: AttributeSyntax,
        providingPeersOf _: some DeclSyntaxProtocol,
        in _: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        []
    }
}

public enum IgnoreProviderMacro: PeerMacro {
    public static func expansion(
        of _: AttributeSyntax,
        providingPeersOf _: some DeclSyntaxProtocol,
        in _: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        []
    }
}

public enum ProviderMacro: MemberMacro, ExtensionMacro {
    public static func expansion(
        of _: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo _: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        let functions: [(FunctionDeclSyntax, String)] =
            declaration.memberBlock.members.compactMap { member in
            guard let function = member.decl.as(FunctionDeclSyntax.self),
                  !hasAttribute(named: "IgnoreProvider", in: function.attributes),
                  let response = responseType(of: function)
            else { return nil }

                return (function, response)
            }

        guard !functions.isEmpty else {
            context.diagnose(Diagnostic(
                node: Syntax(declaration),
                message: ProviderMacroDiagnostic(
                    message: "@Provider requires at least one method returning a @Response type"
                )
            ))
            return []
        }

        let source = registrationsDeclaration(for: functions)
        return [DeclSyntax(stringLiteral: source)]
    }

    public static func expansion(
        of _: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo _: [TypeSyntax],
        in _: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        let responseTypes = declaration.memberBlock.members.compactMap { member -> String? in
            guard let function = member.decl.as(FunctionDeclSyntax.self) else {
                return nil
            }

            guard !hasAttribute(named: "IgnoreProvider", in: function.attributes) else {
                return nil
            }

            return responseType(of: function)
        }

        return responseTypes.map { responseType in
            let source: DeclSyntax =
                "extension \(type.trimmed): PropertyProvider<\(raw: responseType)._FacadeRecipient> {}"
            return source.cast(ExtensionDeclSyntax.self)
        }
    }
}

public enum ResponseMacro: MemberMacro, ExtensionMacro {
    public static func expansion(
        of attribute: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo _: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        let mappings = declaration.memberBlock.members.compactMap { member -> FieldReference? in
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  let attribute = providesAttributes(in: variable.attributes).first,
                  let arguments = attribute.arguments?.as(LabeledExprListSyntax.self),
                  let destination = arguments.first(where: { $0.label == nil })
            else { return nil }

            guard let reference = fieldReference(from: destination.expression) else {
                context.diagnose(Diagnostic(
                    node: Syntax(variable),
                    message: ProviderMacroDiagnostic(
                        message: "@Provides on a response field requires a destination key path"
                    )
                ))
                return nil
            }

            return FieldReference(
                recipient: reference.recipient,
                property: reference.property
            )
        }

        let explicitRecipient: String? = {
            guard let arguments = attribute.arguments?.as(LabeledExprListSyntax.self),
                  let expression = arguments.first(where: { $0.label?.text == "for" })?.expression
            else { return nil }

            return expression.trimmedDescription
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: ".self", with: "")
        }()

        guard let recipient = mappings.first?.recipient ?? explicitRecipient else {
            context.diagnose(Diagnostic(
                node: Syntax(declaration),
                message: ProviderMacroDiagnostic(
                    message: "@Response requires at least one field annotated with @Provides"
                )
            ))
            return []
        }

        guard mappings.allSatisfy({ $0.recipient == recipient }) else {
            context.diagnose(Diagnostic(
                node: Syntax(declaration),
                message: ProviderMacroDiagnostic(
                    message: "All @Response fields must have the same recipient"
                )
            ))
            return []
        }

        let fields = mappings.map { "\(recipient)._\($0.property)ID" }.joined(separator: ", ")
        let assignments = declaration.memberBlock.members.compactMap { member -> String? in
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  let binding = variable.bindings.first,
                  let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
                  let attribute = providesAttributes(in: variable.attributes).first,
                  let arguments = attribute.arguments?.as(LabeledExprListSyntax.self),
                  arguments.contains(where: { $0.label == nil }),
                  let reference = fieldReference(from: arguments.first(where: { $0.label == nil })!.expression)
            else { return nil }

            return """
            user._\(reference.property) = response.\(name)
            if _propertyWasProvided(response.\(name)) {
                loadedFields.insert(\(recipient)._\(reference.property)ID)
            }
            """
        }.joined(separator: "\n        ")

        let nestedAssignments = declaration.memberBlock.members.compactMap { member -> String? in
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  providesAttributes(in: variable.attributes).isEmpty,
                  let binding = variable.bindings.first,
                  let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text
            else { return nil }

            return "loadedFields.formUnion(_applyNestedResponse(response.\(name) as Any, to: &user))"
        }.joined(separator: "\n            ")

        let mappingBody = [assignments, nestedAssignments]
            .filter { !$0.isEmpty }
            .joined(separator: "\n            ")

        return [DeclSyntax(stringLiteral: """
        typealias _FacadeRecipient = \(recipient)
        static let _facadeProvidedFields: Set<PropertyID> = [\(fields)]

        static func _apply(_ response: Self, to user: inout \(recipient)) -> Set<PropertyID> {
            var loadedFields: Set<PropertyID> = []
            \(mappingBody)
            return loadedFields
        }

        func _facadeApply(to target: inout Any) -> Set<PropertyID> {
            guard var user = target as? \(recipient) else { return [] }
            let loadedFields = Self._apply(self, to: &user)
            target = user
            return loadedFields
        }
        """)]
    }

    public static func expansion(
        of _: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo _: [TypeSyntax],
        in _: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        let source: DeclSyntax =
            "extension \(type.trimmed): _FacadeResponseValue {}"
        return [source.cast(ExtensionDeclSyntax.self)]
    }
}

public enum NetworkBackedMacro: AccessorMacro {
    public static func expansion(
        of _: AttributeSyntax,
        providingAccessorsOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [AccessorDeclSyntax] {
        guard let variable = declaration.as(VariableDeclSyntax.self),
              let binding = variable.bindings.first,
              let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text
        else {
            context.diagnose(Diagnostic(
                node: Syntax(declaration),
                message: ProviderMacroDiagnostic(
                    message: "@NetworkBacked can only be attached to a named property"
                )
            ))
            return []
        }

        let propertyID = "Self._\(name)ID"
        let backingProperty = "_\(name)"

        return [AccessorDeclSyntax(stringLiteral: """
        mutating get async throws {
            if _loadedFields.contains(\(propertyID)) {
                return \(backingProperty)
            }

            try await enrich(field: \(propertyID))
            return \(backingProperty)
        }
        """)]
    }
}

public enum FacadeMacro: MemberMacro {
    public static func expansion(
        of _: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo _: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        let properties = declaration.memberBlock.members.compactMap {
            member -> (String, String)? in
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  hasAttribute(named: "NetworkBacked", on: variable),
                  let binding = variable.bindings.first,
                  let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
                  let type = binding.typeAnnotation?.type.trimmedDescription
            else { return nil }

            return (name, type)
        }

        guard !properties.isEmpty else {
            context.diagnose(Diagnostic(
                node: Syntax(declaration),
                message: ProviderMacroDiagnostic(
                    message: "@Facade requires at least one @NetworkBacked property"
                )
            ))
            return []
        }

        let generatedStorage = properties.map { name, type in
            let defaultValue = type.hasSuffix("?") ? " = nil" : ""
            return "var _\(name): \(type)\(defaultValue)"
        }.joined(separator: "\n")

        let typeName = declaration.as(StructDeclSyntax.self)?.name.text
            ?? declaration.as(ClassDeclSyntax.self)?.name.text
            ?? "Facade"

        let ids = properties.map { name, _ in
            "static let _\(name)ID = PropertyID(rawValue: \"\(typeName).\(name)\")"
        }.joined(separator: "\n")

        return [DeclSyntax(stringLiteral: """
        var _loadedFields: Set<PropertyID> = []

        \(ids)

        \(generatedStorage)

        private mutating func enrich(field: PropertyID) async throws {
            let recipientType = ObjectIdentifier(Self.self)
            var foundRegistration = false

            for provider in ProviderRegistry.providers
            where provider.recipientType == recipientType {
                for registration in provider.registrations()
                    where registration.recipientType == recipientType &&
                        (registration.fields.isEmpty || registration.fields.contains(field)) {
                    foundRegistration = true
                    var value: Any = self
                    let loadedFields = try await registration.load(&value)

                    guard var updatedValue = value as? Self else {
                        throw ProviderError.recipientTypeMismatch
                    }

                    updatedValue._loadedFields.formUnion(loadedFields)
                    self = updatedValue

                    if loadedFields.contains(field) {
                        return
                    }
                }
            }

            if foundRegistration {
                return
            }

            throw ProviderError.noProvider(field)
        }
        """)]
    }
}

@main
struct FacadeMacrosPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [
        ProviderMacro.self,
        ProvidesMacro.self,
        IgnoreProviderMacro.self,
        ResponseMacro.self,
        FacadeMacro.self,
        NetworkBackedMacro.self
    ]
}
