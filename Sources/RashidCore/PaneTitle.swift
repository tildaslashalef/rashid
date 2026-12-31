import Foundation

public enum PaneTitle {
    /// A program's title without the folder at its end, for showing beside
    /// that folder. Shells often add it, with the names cut short: ~/C/rashid.
    public static func without(folder: String, in title: String) -> String {
        guard !folder.isEmpty, let space = title.lastIndex(of: " ") else { return title }
        let last = title[title.index(after: space)...].split(separator: "/", omittingEmptySubsequences: false)
        let names = folder.split(separator: "/", omittingEmptySubsequences: false)
        guard last.count == names.count, last.last == names.last,
              zip(last, names).allSatisfy({ short, name in name.hasPrefix(short) && short.isEmpty == name.isEmpty }) else { return title }
        let rest = title[..<space].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? title : rest
    }
}
