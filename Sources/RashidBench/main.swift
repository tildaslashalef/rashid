// Times what a person feels: reading a flood of output, drawing a screen of
// Arabic, finding a word in a long history, and the memory it all takes.
// scripts/perf.sh runs it.
//
//   RashidBench data <dir> [megabytes]   the files the others read
//   RashidBench measure <dir>            a line for each measurement
//   RashidBench print <file>...          prints files to the terminal it runs
//                                        in, and times until that has read all
//   RashidBench report <results> [<results before>]
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments.dropFirst()
let rest = Array(arguments.dropFirst())
do {
    switch (arguments.first, rest.count) {
    case ("data", 1...2):
        var samples = Samples(megabytes: rest.count > 1 ? Int(rest[1]) ?? 200 : 200)
        try samples.write(to: URL(filePath: rest[0]))
    case ("measure", 1): try Measurements(data: URL(filePath: rest[0])).run()
    case ("print", 1...): try printFiles(rest)
    case ("report", 1...2): try report(rest[0], before: rest.count > 1 ? rest[1] : nil)
    default:
        print("usage: RashidBench data <dir> [megabytes] | measure <dir> | print <file>... | report <results> [<results before>]")
        exit(2)
    }
} catch {
    FileHandle.standardError.write(Data("RashidBench: \(error)\n".utf8))
    exit(1)
}
