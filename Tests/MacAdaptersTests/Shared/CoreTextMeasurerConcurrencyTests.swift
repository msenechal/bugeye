import BugeyeCore
import Foundation
import MacAdapters
import Testing

/// Wave 2 contracts A4: `TextMeasuring` is safe from any thread. Eight concurrent tasks measure the same lines off the
/// main actor and get the main actor's answers.
@Suite struct CoreTextMeasurerConcurrencyTests {
    static let lines = [
        "Open the settings and click Save", "Choose Export… in Keynote", "Press ⌘S", "",
        String(repeating: "Wide caption text ", count: 4),
    ]
    static let fonts = [
        FontDescriptor(name: FontDescriptor.systemFontName, size: 13),
        FontDescriptor(name: FontDescriptor.systemFontName, size: 44, weight: 0.4),
    ]

    @MainActor static func mainActorAnswers() -> [TextLineMetrics] {
        let measurer = CoreTextMeasurer()
        return fonts.flatMap { font in lines.map { measurer.measure($0, font: font) } }
    }

    @Test func concurrentMeasuresMatchTheMainActor() async {
        let expected = await Self.mainActorAnswers()
        let answers = await withTaskGroup(of: [TextLineMetrics].self) { group in
            for _ in 0..<8 {
                group.addTask {
                    let measurer = CoreTextMeasurer()
                    var all: [TextLineMetrics] = []
                    for _ in 0..<25 {
                        all = Self.fonts.flatMap { font in Self.lines.map { measurer.measure($0, font: font) } }
                    }
                    return all
                }
            }
            var results: [[TextLineMetrics]] = []
            for await result in group { results.append(result) }
            return results
        }
        #expect(answers.count == 8)
        for answer in answers { #expect(answer == expected) }
    }
}
