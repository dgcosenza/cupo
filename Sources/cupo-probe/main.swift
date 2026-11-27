import Foundation
import CupoProviders

// Diagnostic CLI: checks each provider against this Mac, or counts the tokens in the session logs, and prints the result.
// The logic is in CupoProviders. Progress lines of a token count go to standard error as each call finishes.
let output = await ProbeCLI.execute(arguments: Array(CommandLine.arguments.dropFirst()), progress: { line in
    FileHandle.standardError.write(Data((line + "\n").utf8))
})
FileHandle.standardOutput.write(Data(output.standardOutput.utf8))
FileHandle.standardError.write(Data(output.standardError.utf8))
exit(output.exitCode)
