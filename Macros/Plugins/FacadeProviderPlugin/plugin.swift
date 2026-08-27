import Foundation
import PackagePlugin

@main
struct FacadeProviderPlugin: BuildToolPlugin {
    func createBuildCommands(
        context: PluginContext,
        target: Target
    ) async throws -> [Command] {
        guard let sourceTarget = target as? SourceModuleTarget else {
            return []
        }

        let scanner = try context.tool(named: "FacadeProviderScanner")
        let output = context.pluginWorkDirectoryURL
            .appendingPathComponent("FacadeProviderRegistry.generated.swift")

        return [
            .buildCommand(
                displayName: "Generate facade provider registry",
                executable: scanner.url,
                arguments: [
                    "--output",
                    output.path
                ] + sourceTarget.sourceFiles.map { $0.url.path },
                inputFiles: sourceTarget.sourceFiles.map { $0.url },
                outputFiles: [output]
            )
        ]
    }
}
