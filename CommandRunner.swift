import Foundation

enum CommandRunner {
    struct Output {
        let standard: Data
        let diagnostics: Data
        let status: Int32
    }

    static func run(_ executable: URL, _ arguments: [String]) throws -> Output {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: scratch) }
        let outputURL = scratch.appendingPathComponent("output")
        let errorURL = scratch.appendingPathComponent("diagnostics")
        try Data().write(to: outputURL)
        try Data().write(to: errorURL)
        let input = try FileHandle(forReadingFrom: URL(fileURLWithPath: "/dev/null"))
        let output = try FileHandle(forWritingTo: outputURL)
        let diagnostics = try FileHandle(forWritingTo: errorURL)
        defer {
            try? input.close()
            try? output.close()
            try? diagnostics.close()
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = diagnostics
        try process.run()
        process.waitUntilExit()
        return Output(standard: try Data(contentsOf: outputURL), diagnostics: try Data(contentsOf: errorURL),
                      status: process.terminationStatus)
    }
}
