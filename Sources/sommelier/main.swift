import Foundation

let status = CLI().main(Array(CommandLine.arguments.dropFirst()))
exit(status)
