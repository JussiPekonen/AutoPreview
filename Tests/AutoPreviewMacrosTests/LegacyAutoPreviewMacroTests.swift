import SwiftSyntax
import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
import Testing

@testable import AutoPreviewMacros

@Suite("LegacyAutoPreviewMacro")
struct LegacyAutoPreviewMacroTests {
    private let testMacros: [String: Macro.Type] = [
        "AutoPreview": LegacyAutoPreviewMacro.self
    ]

    /// The unique name `assertMacroExpansion`'s own expansion context
    /// generates for `hint` (the compiler's real one is a mangled `$s…`
    /// name instead).
    private func uniqueName(_ hint: String) -> String {
        "__macro_local_\(hint.count)\(hint)fMu_"
    }

    @Test("Expands on its own to just the PreviewProvider struct, after the struct")
    func expansion() {
        assertMacroExpansion(
            """
            @AutoPreview
            struct GreetingCard {
            }
            """,
            expandedSource: """
            struct GreetingCard {
            }

            struct GreetingCard_Previews: PreviewProvider {
                static var previews: some View {
                    GreetingCard.autoPreview()
                }
            }
            """,
            macros: testMacros
        )
    }

    @Test("Expands after an extension, with a unique struct name")
    func expansionOnExtension() {
        assertMacroExpansion(
            """
            @AutoPreview
            extension GreetingCard: AutoPreviewable {
            }
            """,
            expandedSource: """
            extension GreetingCard: AutoPreviewable {
            }

            struct \(uniqueName("GreetingCard_Previews")): PreviewProvider {
                static var previews: some View {
                    GreetingCard.autoPreview()
                }
            }
            """,
            macros: testMacros
        )
    }

    @Test("Expands after an extension of a qualified type, referring to it as written")
    func expansionOnQualifiedExtension() {
        assertMacroExpansion(
            """
            @AutoPreview
            extension Feature.GreetingCard: AutoPreviewable {
            }
            """,
            expandedSource: """
            extension Feature.GreetingCard: AutoPreviewable {
            }

            struct \(uniqueName("Feature_GreetingCard_PreviewProvider")): PreviewProvider {
                static var previews: some View {
                    Feature.GreetingCard.autoPreview()
                }
            }
            """,
            macros: testMacros
        )
    }

    @Test("Bases an extension's unique struct name on its extended type's name components", arguments: [
        ("GreetingCard", "GreetingCard_Previews"),
        ("Wrapper<GreetingCard>", "Wrapper_Previews"),
        ("Feature.`GreetingCard`", "Feature_GreetingCard_PreviewProvider"),
        ("App.Feature.GreetingCard", "App_Feature_GreetingCard_PreviewProvider"),
        ("Feature.`Greeting Card`", "Feature_x2E__x60_Greeting_x20_Card_x60__Previews"),
        ("[GreetingCard]", "_x5B_GreetingCard_x5D__Previews"),
    ])
    func uniqueNameHint(extendedType: String, hint: String) {
        let type = TypeSyntax(stringLiteral: extendedType)
        #expect(LegacyAutoPreviewMacro.uniqueNameHint(for: type) == hint)
    }

    @Test("Names a nested struct's PreviewProvider after the struct alone, right after it inside the enclosing type")
    func expansionOnNestedType() {
        assertMacroExpansion(
            """
            enum Feature {
                @AutoPreview
                struct GreetingCard {
                }
            }
            """,
            expandedSource: """
            enum Feature {
                struct GreetingCard {
                }

                struct GreetingCard_Previews: PreviewProvider {
                    static var previews: some View {
                        GreetingCard.autoPreview()
                    }
                }
            }
            """,
            macros: testMacros
        )
    }

    @Test("Names a struct nested in an extension after the struct alone too")
    func expansionInsideExtension() {
        assertMacroExpansion(
            """
            extension App.Feature {
                @AutoPreview
                struct GreetingCard {
                }
            }
            """,
            expandedSource: """
            extension App.Feature {
                struct GreetingCard {
                }

                struct GreetingCard_Previews: PreviewProvider {
                    static var previews: some View {
                        GreetingCard.autoPreview()
                    }
                }
            }
            """,
            macros: testMacros
        )
    }

    @Test("Names a backtick-escaped keyword struct's PreviewProvider after its bare name")
    func expansionOnKeywordNamedType() {
        assertMacroExpansion(
            """
            @AutoPreview
            struct `class` {
            }
            """,
            expandedSource: """
            struct `class` {
            }

            struct class_Previews: PreviewProvider {
                static var previews: some View {
                    `class`.autoPreview()
                }
            }
            """,
            macros: testMacros
        )
    }

    @Test("Wraps a raw-identifier struct's PreviewProvider name in backticks")
    func expansionOnRawIdentifierType() {
        assertMacroExpansion(
            """
            @AutoPreview
            struct `Greeting Card` {
            }
            """,
            expandedSource: """
            struct `Greeting Card` {
            }

            struct `Greeting Card_Previews`: PreviewProvider {
                static var previews: some View {
                    `Greeting Card`.autoPreview()
                }
            }
            """,
            macros: testMacros
        )
    }

    @Test("Expands a struct declared inside a function after it, in the function body")
    func expansionOnLocalType() {
        assertMacroExpansion(
            """
            enum Feature {
                func makeView() {
                    @AutoPreview
                    struct GreetingCard {
                    }
                }
            }
            """,
            expandedSource: """
            enum Feature {
                func makeView() {
                    struct GreetingCard {
                    }

                    struct GreetingCard_Previews: PreviewProvider {
                        static var previews: some View {
                            GreetingCard.autoPreview()
                        }
                    }
                }
            }
            """,
            macros: testMacros
        )
    }

    @Test("Sanitizes distinct extended-type spellings to distinct names")
    func sanitizingIsOneToOne() {
        let spellings = ["GreetingCard", "[GreetingCard]", "Feature.GreetingCard", "Feature_GreetingCard", "Feature__GreetingCard"]
        let sanitized = spellings.map(AutoPreviewMacroArgument.sanitizedIdentifier(from:))
        #expect(Set(sanitized).count == spellings.count)
    }

    @Test("Attaching to a class, enum, or actor emits an error and expands to nothing", arguments: ["class", "enum", "actor"])
    func nonStructTypeEmitsDiagnostic(keyword: String) {
        assertMacroExpansion(
            """
            @AutoPreview
            \(keyword) GreetingCard {
            }
            """,
            expandedSource: """
            \(keyword) GreetingCard {
            }
            """,
            diagnostics: [
                DiagnosticSpec(
                    message: "@AutoPreview can only be attached to a struct or an extension of a struct",
                    line: 1,
                    column: 1
                )
            ],
            macros: testMacros
        )
    }

    @Test("Attaching to something that names no type at all emits an error and expands to nothing")
    func nonTypeDeclarationEmitsDiagnostic() {
        assertMacroExpansion(
            """
            @AutoPreview
            var greetingCard: Int
            """,
            expandedSource: """
            var greetingCard: Int
            """,
            diagnostics: [
                DiagnosticSpec(
                    message: "@AutoPreview can only be attached to a struct or an extension of a struct",
                    line: 1,
                    column: 1
                )
            ],
            macros: testMacros
        )
    }
}
