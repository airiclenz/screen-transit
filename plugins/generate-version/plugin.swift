import PackagePlugin

// -----------------------------------------------------------------------------
/// Generates Version.swift from the VERSION file at the package root so the
/// version string has a single source of truth. Runs as a build-tool plugin:
/// the generated file lives in the plugin work directory and is compiled into
/// the executable target — nothing is written into sources/ or committed.
@main
struct GenerateVersion: BuildToolPlugin {

    // -------------------------------------------------------------------------
    /// Emits one dependency-tracked command that rewrites the generated file
    /// only when VERSION changes, so incremental builds stay incremental.
    func createBuildCommands(
        context: PluginContext,
        target: Target
    ) throws -> [Command] {
        let versionFile = context.package.directory.appending("VERSION")
        let outputFile = context.pluginWorkDirectory.appending("Version.swift")

        // sh -c script: $0 is the VERSION path, $1 the output path. read takes
        // the first line without its surrounding whitespace, so the constant
        // holds the bare version string. No command substitution: the build
        // system expands a dollar-paren sequence in arguments as its own
        // build setting and would pass the shell an empty string.
        let script = "read -r version < \"$0\"; "
            + "printf '// Auto-generated from VERSION by the "
            + "GenerateVersion plugin — do not edit.\\nlet appVersion = "
            + "\"%s\"\\n' \"$version\" > \"$1\""

        return [
            .buildCommand(
                displayName: "Generating Version.swift from VERSION",
                executable: Path("/bin/sh"),
                arguments: ["-c", script, versionFile.string, outputFile.string],
                inputFiles: [versionFile],
                outputFiles: [outputFile]
            )
        ]
    }
}
