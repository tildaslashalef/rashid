import Foundation
import Testing
@testable import RashidCore

/// A line as it is seen from left to right, with each stretch that is read
/// from right to left in ‹ ›, its words in the order on screen.
func read(_ text: String, role: Cell.Role = .output, direction: TextDirection = .automatic, cursor: Int? = nil) -> String {
    var row = ScreenRow(text, columns: text.unicodeScalars.count + 4)
    for column in 0..<row.textEnd { row.cells[column].role = role }
    let screen = Screen(columns: row.cells.count, rows: [row], selections: [nil], cursor: cursor.map { Cursor(row: 0, column: $0) })
    let order = LineOrder.order(screen, direction: direction, arabicAtRight: false)[0]
    var out = "", run: [Int] = []
    func flush() {
        guard let first = run.first else { return }
        var view = String.UnicodeScalarView()
        for column in run.sorted() { view.append(Unicode.Scalar(row.cells[column].isBlank ? 0x20 : row.cells[column].scalar)!) }
        let text = String(view)
        out += order.isRightToLeft(first) ? "‹" + text.split(separator: " ", omittingEmptySubsequences: false).reversed().joined(separator: " ") + "›" : text
        run = []
    }
    for column in order.logical where column < row.textEnd {
        if let last = run.last, order.isRightToLeft(last) != order.isRightToLeft(column) || column != last + (order.isRightToLeft(column) ? -1 : 1) { flush() }
        run.append(column)
    }
    flush()
    return out
}

@Suite struct ReadingTests {
    // MARK: Sentences in lines that start in English

    @Test(arguments: [
        ("a91fe02 fix: أصلح حساب الخصم في cart.ts قبل الإصدار", "a91fe02 fix: ‹الإصدار قبل ›cart.ts‹ في الخصم حساب أصلح›"),
        ("c03d7b6 انقل الضريبة إلى tax.ts", "c03d7b6 tax.ts‹ إلى الضريبة انقل›"),
        ("feat: أضف دعم TypeScript", "feat: TypeScript‹ دعم أضف›"),
        ("Swift هي لغة برمجة من Apple للأجهزة.", "Swift ‹.للأجهزة ›Apple‹ من برمجة لغة هي›"),
        ("ERROR فشل الاتصال بالخادم db-1", "ERROR db-1‹ بالخادم الاتصال فشل›"),
        ("fix: أصلح الخطأ (انظر cart.ts) قبل النشر", "fix: ‹النشر قبل (›cart.ts‹ انظر) الخطأ أصلح›"),
    ])
    func aSentenceIsReadAsOne(text: String, expected: String) {
        // The full stop and the brackets are compared as they are stored.
        let seen = read(text)
        #expect(Self.words(seen) == Self.words(expected), "\(seen)")
    }

    /// The runs without the punctuation, whose place in a run read from the
    /// right is hard to write down.
    static func words(_ text: String) -> String { text.filter { !".()،".contains($0) } }

    // MARK: Lines with a structure of their own

    @Test(arguments: [
        (#""title": "أصلح حساب الخصم", "author": "أحمد", "count": 3"#, #""title": "‹الخصم حساب أصلح›", "author": "‹أحمد›", "count": 3"#),
        (#""welcome" = "أهلا بك في التطبيق";"#, #""welcome" = "‹التطبيق في بك أهلا›";"#),
        ("a91fe02 أحمد السباعي fix: أصلح حساب الخصم", "a91fe02 ‹السباعي أحمد› fix: ‹الخصم حساب أصلح›"),
        ("INFO تم حفظ الملف بنجاح user_id=42 took=13ms", "INFO ‹بنجاح الملف حفظ تم› user_id=42 took=13ms"),
        ("error: لا يمكن فتح الملف config.json للقراءة: Permission denied", "error: ‹للقراءة ›config.json‹ الملف فتح يمكن لا›: Permission denied"),
        ("a91fe02 أحمد السباعي <a@b.com> أصلح الخطأ", "a91fe02 ‹السباعي أحمد› <a@b.com> ‹الخطأ أصلح›"),
        ("a91fe02 (أحمد السباعي 2026-12-23 15:04:06 +0200 12) const x", "a91fe02 (‹السباعي أحمد› 2026-12-23 15:04:06 +0200 12) const x"),
        ("name=أحمد city=دبي", "name=‹أحمد› city=‹دبي›"),
        (#"let names = ["أحمد", "سارة علي"]"#, #"let names = ["‹أحمد›", "‹علي سارة›"]"#),
        (#"let title = "أهلا بك" // تعليق عن total هنا"#, #"let title = "‹بك أهلا›" // ‹هنا ›total‹ عن تعليق›"#),
        ("echo مرحبا done", "echo ‹مرحبا› done"),
        ("echo مرحبا 5 done", "echo ‹مرحبا› 5 done"),
    ])
    func theStructureStays(text: String, expected: String) { #expect(read(text) == expected) }

    /// The brackets of code belong to its name, also with spaces in them.
    @Test(arguments: [
        ("الدالة foo(bar, baz) ترجع قيمة", "foo(bar, baz)"),
        ("استخدم print(name, age).", "print(name, age)"),
        ("المصفوفة items[a, b] مرتبة", "items[a, b]"),
        ("نفّذ map(x, f(y, z))[0, 1] الآن", "map(x, f(y, z))[0, 1]"),
        ("افتح [the guide](https://a.b/c) الآن", "[the guide](https://a.b/c)"),
        ("استخدم `foo(a, b)` هنا", "foo(a, b)"),
        ("الـfoo(a, b) هنا", "foo(a, b)"),
        ("fix: أصلح foo(bar, baz) في الملف", "foo(bar, baz)"),
    ])
    func codeKeepsItsBrackets(text: String, code: String) {
        #expect(read(text).contains(code), "\(read(text))")
    }

    /// A remark in brackets is part of the sentence.
    @Test func otherBracketsFollowTheSentence() {
        #expect(!read("انظر (see docs, page 3) للمزيد").contains("(see docs, page 3)"))
        #expect(!read("المصفوفة [1, 2, 3] مرتبة").contains("[1, 2, 3]"))
    }

    /// It stays where it is while its end is typed.
    @Test func codeDoesNotJumpWhileItIsTyped() {
        for text in ["الدالة foo(bar, ba", "الدالة foo(bar, baz", "الدالة foo(bar, baz)"] {
            #expect(read(text, role: .input).hasPrefix("foo(bar, ba"), "\(read(text, role: .input))")
        }
    }

    @Test func numbersAfterArabicReadLeftToRight() {
        #expect(read("fix: الخصم (#376) today") == "fix: ‹الخصم› (#376) today")
        #expect(read("Updated: آخر تحديث 2026-12-23").contains("2026-12-23"))
        #expect(read("في 2026-12-23 تم النشر").contains("2026-12-23"))
    }

    @Test func leftToRightTurnsItOff() {
        #expect(read("fix: أصلح الخصم في cart.ts قبل الإصدار", direction: .leftToRight) == "fix: ‹في الخصم أصلح› cart.ts ‹الإصدار قبل›")
    }

    /// Nothing jumps while a command is typed.
    @Test func whatIsTypedIsOrderedAsBefore() {
        #expect(read("git add أصلح الخصم في cart.ts قبل الإصدار", role: .input) == "git add ‹في الخصم أصلح› cart.ts ‹الإصدار قبل›")
    }

    /// The first letter in the quotes decides, so this holds from the start.
    @Test func aQuotationHasItsOwnDirection() {
        #expect(read(#"git commit -m "أصلح cart.ts قبل الإصدار""#, role: .input) == #"git commit -m "‹الإصدار قبل ›cart.ts‹ أصلح›""#)
        #expect(read(#"git commit -m "fix: الخصم""#, role: .input) == #"git commit -m "fix: ‹الخصم›""#)
    }

    // MARK: Paths and names

    @Test(arguments: [
        ("ls مستندات/ملف-أول.txt", "ls ‹مستندات›/‹ملف-أول›.txt"),
        ("ls مستندات/ملف-أول.txt مستندات/ملف-ثان.txt", "ls ‹مستندات›/‹ملف-أول›.txt ‹مستندات›/‹ملف-ثان›.txt"),
        ("cd /Users/me/مستندات/تقارير/ملف.txt", "cd /Users/me/‹مستندات›/‹تقارير›/‹ملف›.txt"),
        ("cd ../مشاريع/متجر", "cd ../‹مشاريع›/‹متجر›"),
        ("cd مستندات/", "cd ‹مستندات›/"),
        ("vim src/مكونات/زر", "vim src/‹مكونات›/‹زر›"),
        ("src/مكونات/زر.swift:12:5: error", "src/‹مكونات›/‹زر›.swift:12:5: error"),
        ("open https://example.com/ar/متجر?id=5", "open https://example.com/ar/‹متجر›?id=5"),
    ])
    func aPathIsReadFromLeftToRight(text: String, expected: String) {
        #expect(read(text) == expected)
        #expect(read(text, role: .input) == expected)
    }

    /// What grep -n and compilers print: the place stays at the left, as a line
    /// number does, and the text after it has its own direction.
    @Test(arguments: [
        ("مصر-القديمة.md:3:- توحدت البلاد", "‹مصر-القديمة›.md:3:‹البلاد توحدت -›"),
        ("مصر-القديمة.md:1:# مصر", "‹مصر-القديمة›.md:1:‹مصر #›"),
        ("notes/حجر.md:12:ظلت صامتة", "notes/‹حجر›.md:12:‹صامتة ظلت›"),
        ("cart.ts:12:5:ظلت total صامتة", "cart.ts:12:5:‹صامتة ›total‹ ظلت›"),
        ("حجر.md:12:let x = 5", "‹حجر›.md:12:let x = 5"),
        // Not a place in a file.
        ("الساعة 12:30: بدأ", "‹بدأ :›12:30‹ الساعة›"),
        ("ملف.txt: غير موجود", "‹موجود غير :›‹ملف›.txt"),
    ])
    func aPlaceInAFileStaysAtTheLeft(text: String, expected: String) {
        let seen = read(text)
        #expect(seen == expected, "\(seen)")
    }

    @Test func aPathInAnArabicLineIsOnePiece() {
        #expect(read("افتح مستندات/ملف.txt ثم احفظ") == "‹احفظ ثم ›‹مستندات›/‹ملف›.txt‹ افتح›")
        #expect(read("راجع https://example.com/ar/متجر?id=5 الآن") == "‹الآن ›https://example.com/ar/‹متجر›?id=5‹ راجع›")
    }

    @Test func aSlashBetweenWordsIsNoPath() {
        #expect(read("نص و/أو صورة (نعم/لا)") == "‹(نعم/لا) صورة و/أو نص›")
    }

    @Test func namesKeepTheirSigns() {
        #expect(read("استعمل --force مع C++ و .NET") == "‹›.NET‹ و ›C++‹ مع ›--force‹ استعمل›".replacing("‹›", with: ""))
    }

    @Test(arguments: ["a \"مرحبا (نص ab) ثم\" x/y ../م", "(((م a", "\"م", "م/", "a: م b م م c d e f م م", "'م' 'ab م' م\\ ن.txt", "a=م| م @م", "م 1-2 3:4 --"])
    func everyPlaceIsUsedOnce(text: String) {
        for role in [Cell.Role.output, .input] {
            for direction in TextDirection.allCases {
                var row = ScreenRow(text, columns: 60)
                for column in 0..<row.textEnd { row.cells[column].role = role }
                let screen = Screen(columns: 60, rows: [row], selections: [nil], cursor: Cursor(row: 0, column: row.textEnd))
                #expect(LineOrder.order(screen, direction: direction, arabicAtRight: true)[0].logical.sorted() == Array(0..<60))
            }
        }
    }
}
