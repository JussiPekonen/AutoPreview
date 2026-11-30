import SwiftParser
import Testing

@testable import TestablePreviewsGenerator

@Suite("AutoPreviewableConformanceCollector")
struct AutoPreviewableConformanceCollectorTests {
    private func collector(for source: String) -> AutoPreviewableConformanceCollector {
        let collector = AutoPreviewableConformanceCollector()
        collector.walk(Parser.parse(source: source))
        return collector
    }

    /// The names the generator would register for these source files.
    private func conformingStructNames(_ sources: String...) -> [String] {
        AutoPreviewableConformanceCollector.conformingStructNames(in: sources.map(collector(for:)))
    }

    @Test("Finds a top-level conforming struct")
    func topLevelStruct() {
        let collector = collector(
            for: """
            struct GreetingCard: View, AutoPreviewable {
                var body: some View { EmptyView() }
            }
            """
        )
        #expect(collector.structConformances.map(\.simpleName) == ["GreetingCard"])
        #expect(collector.structConformances.map(\.qualifiedName) == ["GreetingCard"])
        #expect(AutoPreviewableConformanceCollector.conformingStructNames(in: [collector]) == ["GreetingCard"])
    }

    @Test("Finds conformance declared via an extension of a struct")
    func conformanceViaExtension() {
        let names = conformingStructNames(
            """
            struct GreetingCard: View {
                var body: some View { EmptyView() }
            }

            extension GreetingCard: AutoPreviewable {
                static var previewData: [PreviewData<String>] { [] }
                static func previewBuilder(data: String) -> some View { EmptyView() }
            }
            """
        )
        #expect(names == ["GreetingCard"])
    }

    @Test("Resolves an extension against a struct declared in another file")
    func conformanceViaExtensionInAnotherFile() {
        let names = conformingStructNames(
            """
            extension Feature.GreetingCard: AutoPreviewable {}
            """,
            """
            enum Feature {
                struct GreetingCard: View {
                    var body: some View { EmptyView() }
                }
            }
            """
        )
        #expect(names == ["Feature.GreetingCard"])
    }

    @Test("Ignores an extension of a type that isn't a struct declared in the target")
    func extensionOfNonStructIsIgnored() {
        let names = conformingStructNames(
            """
            class ClassView {}
            enum EnumView {}
            actor ActorView {}

            extension ClassView: AutoPreviewable {}
            extension EnumView: AutoPreviewable {}
            extension ActorView: AutoPreviewable {}
            extension SomeOtherModuleView: AutoPreviewable {}
            """
        )
        #expect(names.isEmpty)
    }

    @Test("Matches an extension spelled with backticks against the struct's own spelling")
    func extensionWithBackticksMatches() {
        let names = conformingStructNames(
            """
            struct GreetingCard {}
            extension `GreetingCard`: AutoPreviewable {}
            """
        )
        #expect(names == ["`GreetingCard`"])
    }

    @Test("Reports the fully namespaced name for a nested conforming struct")
    func nestedTypeGetsQualifiedName() {
        let collector = collector(
            for: """
            enum Feature {
                struct GreetingCard: AutoPreviewable {
                    static var previewData: [PreviewData<String>] { [] }
                    static func previewBuilder(data: String) -> some View { EmptyView() }
                }
            }
            """
        )
        #expect(collector.structConformances.map(\.simpleName) == ["GreetingCard"])
        #expect(collector.structConformances.map(\.qualifiedName) == ["Feature.GreetingCard"])
    }

    @Test("Qualifies a struct declared inside an extension with the extended type's name")
    func structInsideExtensionGetsQualifiedName() {
        let names = conformingStructNames(
            """
            extension App.Feature {
                struct GreetingCard: AutoPreviewable {}
            }
            """
        )
        #expect(names == ["App.Feature.GreetingCard"])
    }

    @Test("Ignores structs declared locally inside a function, closure, or accessor")
    func localStructsAreIgnored() {
        let names = conformingStructNames(
            """
            enum Feature {
                func makeView() {
                    struct InFunction: AutoPreviewable {}
                }
                static let closure = {
                    struct InClosure: AutoPreviewable {}
                }
                var computed: Int {
                    struct InAccessor: AutoPreviewable {}
                    return 0
                }
            }
            """
        )
        #expect(names.isEmpty)
    }

    @Test("Ignores types that don't conform")
    func nonConformingTypeIsIgnored() {
        let names = conformingStructNames(
            """
            struct PlainView: View {
                var body: some View { EmptyView() }
            }
            """
        )
        #expect(names.isEmpty)
    }

    @Test("Ignores conforming classes, enums, and actors, but finds structs nested inside them")
    func onlyStructsAreReported() {
        let names = conformingStructNames(
            """
            struct StructView: AutoPreviewable {}
            class ClassView: AutoPreviewable {
                struct Nested: AutoPreviewable {}
            }
            enum EnumView: AutoPreviewable {}
            actor ActorView: AutoPreviewable {}
            """
        )
        #expect(names == ["ClassView.Nested", "StructView"])
    }

    @Test("Reports a struct only once, even if declared conforming more than once")
    func duplicatesAreMerged() {
        let names = conformingStructNames(
            """
            struct GreetingCard: AutoPreviewable {}
            extension GreetingCard: AutoPreviewable {}
            """
        )
        #expect(names == ["GreetingCard"])
    }
}

@Suite("GeneratedSourceBuilder")
struct GeneratedSourceBuilderTests {
    @Test("Renders a resolveTestPreview that always returns nil when nothing was found")
    func emptyConformances() {
        let source = GeneratedSourceBuilder.makeSource(conformingTypeNames: [])
        #expect(source.contains("import AutoPreview"))
        #expect(source.contains("final class TestablePreviews"))
        #expect(source.contains("static func setContent("))
        #expect(source.contains("private static func resolveTestPreview(viewTag: String, dataTag: String) -> AnyView? {"))
        #expect(source.contains("return nil"))
        #expect(!source.contains("switch viewTag"))
    }

    @Test("Renders a switch case that looks up each conforming type's own previewData by name")
    func nonEmptyConformances() {
        let source = GeneratedSourceBuilder.makeSource(conformingTypeNames: ["Feature.GreetingCard"])
        #expect(source.contains(#"case "Feature.GreetingCard":"#))
        #expect(source.contains(
            "Feature.GreetingCard.previewData.first(where: { $0.description == dataTag })?.data"
        ))
        #expect(source.contains("return AnyView(Feature.GreetingCard.previewBuilder(data: data))"))
    }

    @Test("Deduplicates repeated names into a single switch case")
    func duplicateNamesAreDeduplicated() {
        let source = GeneratedSourceBuilder.makeSource(conformingTypeNames: ["GreetingCard", "GreetingCard"])
        let occurrences = source.components(separatedBy: #"case "GreetingCard":"#).count - 1
        #expect(occurrences == 1)
    }

    @Test("Matches a back-ticked name both as written and without backticks")
    func backtickedNameMatchesBothSpellings() {
        let source = GeneratedSourceBuilder.makeSource(conformingTypeNames: ["Feature.`My View`"])
        #expect(source.contains(#"case "Feature.My View", "Feature.`My View`":"#))
        #expect(source.contains("return AnyView(Feature.`My View`.previewBuilder(data: data))"))
    }

    @Test("Merges spellings that differ only in backticks into a single switch case")
    func backtickVariantsAreMerged() {
        let source = GeneratedSourceBuilder.makeSource(conformingTypeNames: ["GreetingCard", "`GreetingCard`"])
        #expect(source.contains(#"case "GreetingCard", "`GreetingCard`":"#))
        let occurrences = source.components(separatedBy: "case ").count - 1
        #expect(occurrences == 1)
    }

    @Test("Escapes quotes and backslashes in the switch case label defensively")
    func escapesSpecialCharacters() {
        let source = GeneratedSourceBuilder.makeSource(conformingTypeNames: [#"Weird"Name"#])
        // The generated case label should read `case "Weird\"Name":` — i.e.
        // the embedded quote is backslash-escaped rather than breaking the
        // literal. The value side (`Weird"Name.previewData`, etc.) is raw
        // Swift code, not a string, so it isn't escaped the same way.
        #expect(source.contains(#""Weird\"Name""#))
    }
}
