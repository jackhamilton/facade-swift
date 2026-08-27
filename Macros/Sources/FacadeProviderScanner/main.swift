import Foundation
import SwiftParser
import SwiftSyntax

struct FacadeField {
    let recipient: String
    let name: String
}

struct ProvidedField {
    let recipient: String
    let name: String
}

struct Response {
    let name: String
}

struct Provider {
    let name: String
}

final class DeclarationCollector: SyntaxVisitor {
    var facadeFields: [FacadeField] = []
    var providedFields: [ProvidedField] = []
    var providers: [Provider] = []

    override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
        if hasAttribute("Facade", in: node.attributes) {
            for member in node.memberBlock.members {
                guard let variable = member.decl.as(VariableDeclSyntax.self),
                      hasAttribute("NetworkBacked", in: variable.attributes),
                      let binding = variable.bindings.first,
                      let pattern = binding.pattern.as(IdentifierPatternSyntax.self)
                else { continue }

                facadeFields.append(FacadeField(
                    recipient: node.name.text,
                    name: pattern.identifier.text
                ))
            }
        }

        if hasAttribute("Response", in: node.attributes) {
            for member in node.memberBlock.members {
                guard let variable = member.decl.as(VariableDeclSyntax.self) else { continue }
                let attributes = attributes(named: "Provides", in: variable.attributes)
                for attribute in attributes {
                    providedFields.append(contentsOf: parseProvidedFields(attribute))
                }
            }
        }

        return .visitChildren
    }

    override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
        guard hasAttribute("Provider", in: node.attributes) else {
            return .visitChildren
        }

        providers.append(Provider(name: node.name.text))

        return .skipChildren
    }
}

func hasAttribute(_ name: String, in attributes: AttributeListSyntax) -> Bool {
    attributes.contains { element in
        guard let attribute = element.as(AttributeSyntax.self) else { return false }
        return attribute.attributeName.trimmedDescription == name
    }
}

func attributes(named name: String, in attributes: AttributeListSyntax) -> [AttributeSyntax] {
    attributes.compactMap { element in
        guard let attribute = element.as(AttributeSyntax.self),
              attribute.attributeName.trimmedDescription == name
        else { return nil }
        return attribute
    }
}

func keyPathComponents(from expression: ExprSyntax) -> [String]? {
    let text = expression.trimmedDescription
        .replacingOccurrences(of: " ", with: "")
    guard text.first == "\\" else { return nil }
    return text.dropFirst().split(separator: ".").map(String.init)
}

func parseProvidedFields(_ attribute: AttributeSyntax) -> [ProvidedField] {
    guard let arguments = attribute.arguments?.as(LabeledExprListSyntax.self) else {
        return []
    }

    let destinations = arguments.filter { $0.label == nil }
    return destinations.compactMap { argument in
        guard let destination = keyPathComponents(from: argument.expression),
              destination.count >= 2,
              let rawName = destination.last
        else { return nil }

        let name = rawName.hasPrefix("_")
            ? String(rawName.dropFirst())
            : rawName

        return ProvidedField(
            recipient: destination[0],
            name: name
        )
    }
}

func main() throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.count >= 2, arguments[0] == "--output" else {
        throw NSError(domain: "FacadeProviderScanner", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Usage: --output <path> <source files...>"
        ])
    }

    let output = arguments[1]
    let sourceFiles = arguments.dropFirst(2)
    let collector = DeclarationCollector(viewMode: .sourceAccurate)

    for sourceFile in sourceFiles {
        let source = try String(contentsOfFile: sourceFile, encoding: .utf8)
        let tree = Parser.parse(source: source)
        collector.walk(tree)
    }

    var generated = "import FacadeMacros\n\n"
    var errors: [String] = []

    for field in collector.facadeFields {
        let provided = collector.providedFields.contains {
            $0.recipient == field.recipient && $0.name == field.name
        }

        if !provided {
            errors.append("No provider registered for \(field.recipient).\(field.name)")
        }
    }

    if errors.isEmpty {
        generated += "enum ProviderRegistry {\n"
        generated += "    static let providers: [AnyPropertyProvider] = [\n"
        generated += collector.providers.map {
            "        AnyPropertyProvider(\($0.name).shared)"
        }.joined(separator: ",\n")
        generated += "\n    ]\n}\n"
    } else {
        for error in errors {
            generated += "#error(\"\(error)\")\n"
        }
    }

    try generated.write(toFile: output, atomically: true, encoding: .utf8)
}

try main()
