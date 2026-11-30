import SwiftSyntax

/// Walks a parsed source file looking for `AutoPreviewable` conformances
/// on structs: struct declarations listing `AutoPreviewable` in their
/// inheritance clause, and extensions doing the same.
///
/// Only structs count. Classes, enums, and actors are never reported,
/// even if they conform. An extension doesn't say what kind of type it
/// extends, so it's reported only as a *candidate*. `declaredStructNames`
/// records every struct declared in the file, and
/// `conformingStructNames(in:)` keeps a candidate only if a struct with
/// that name is declared somewhere in the target, which may be in another
/// file.
///
/// Tracks a stack of enclosing type names so nested types are reported with
/// their full dotted path (e.g. a `GreetingCard` nested inside `enum
/// Feature`, or inside `extension Feature`, is reported as
/// `"Feature.GreetingCard"`). Types declared inside a function, closure,
/// or accessor body are local to it and can't be referred to from the
/// generated registry, so those bodies are skipped entirely.
///
/// This is purely syntactic: it matches on the literal name
/// `AutoPreviewable` in an inheritance clause, not on real type-checked
/// conformance. That's the right tradeoff here — the generator runs as a
/// standalone build-time executable with no access to a type checker; any
/// struct that doesn't actually satisfy `AutoPreviewable` will fail to
/// compile on its own regardless of what this tool records.
final class AutoPreviewableConformanceCollector: SyntaxVisitor {
    /// One discovered conformance: the type's simple name, and its fully
    /// dotted, namespaced name as written in source.
    struct Conformance: Hashable {
        let simpleName: String
        let qualifiedName: String
    }

    /// Structs declared with `AutoPreviewable` in their own inheritance
    /// clause.
    private(set) var structConformances: [Conformance] = []
    /// Extensions declaring `AutoPreviewable` conformance, whatever kind
    /// of type they extend.
    private(set) var extensionConformances: [Conformance] = []
    /// The qualified name of every struct declared in the file, whether
    /// it conforms or not.
    private(set) var declaredStructNames: Set<String> = []

    private var nestingStack: [String] = []

    init() {
        super.init(viewMode: .sourceAccurate)
    }

    /// Every conformance found in `collectors` (one per source file of a
    /// target) that is definitely on a struct, de-duplicated and sorted
    /// by qualified name.
    static func conformingStructNames(in collectors: [AutoPreviewableConformanceCollector]) -> [String] {
        let declaredStructKeys = Set(collectors.flatMap(\.declaredStructNames).map(matchKey(for:)))
        let structNames = collectors.flatMap(\.structConformances).map(\.qualifiedName)
        let extendedStructNames = collectors.flatMap(\.extensionConformances)
            .map(\.qualifiedName)
            .filter { declaredStructKeys.contains(matchKey(for: $0)) }
        return Set(structNames + extendedStructNames).sorted()
    }

    // MARK: - Nominal type declarations

    override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
        let qualifiedName = qualified(node.name.text)
        declaredStructNames.insert(qualifiedName)
        if conformsToAutoPreviewable(node.inheritanceClause) {
            structConformances.append(Conformance(simpleName: node.name.text, qualifiedName: qualifiedName))
        }
        nestingStack.append(node.name.text)
        return .visitChildren
    }

    override func visitPost(_ node: StructDeclSyntax) {
        nestingStack.removeLast()
    }

    // Classes, enums, and actors are never reported themselves, but still
    // namespace the structs nested inside them.

    override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
        nestingStack.append(node.name.text)
        return .visitChildren
    }

    override func visitPost(_ node: ClassDeclSyntax) {
        nestingStack.removeLast()
    }

    override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind {
        nestingStack.append(node.name.text)
        return .visitChildren
    }

    override func visitPost(_ node: EnumDeclSyntax) {
        nestingStack.removeLast()
    }

    override func visit(_ node: ActorDeclSyntax) -> SyntaxVisitorContinueKind {
        nestingStack.append(node.name.text)
        return .visitChildren
    }

    override func visitPost(_ node: ActorDeclSyntax) {
        nestingStack.removeLast()
    }

    // MARK: - Extensions

    override func visit(_ node: ExtensionDeclSyntax) -> SyntaxVisitorContinueKind {
        let extendedTypeName = node.extendedType.trimmedDescription
        let qualifiedName = qualified(extendedTypeName)

        if conformsToAutoPreviewable(node.inheritanceClause) {
            extensionConformances.append(
                Conformance(simpleName: lastComponent(of: extendedTypeName), qualifiedName: qualifiedName)
            )
        }

        // Types declared inside the extension's body are nested in the
        // extended type, exactly as if they were declared in the type
        // itself (`extension Feature { struct GreetingCard }` declares
        // `Feature.GreetingCard`).
        nestingStack.append(extendedTypeName)
        return .visitChildren
    }

    override func visitPost(_ node: ExtensionDeclSyntax) {
        nestingStack.removeLast()
    }

    // MARK: - Local scopes

    override func visit(_ node: CodeBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    // MARK: - Private

    private func qualified(_ name: String) -> String {
        (nestingStack + [name]).joined(separator: ".")
    }

    private func conformsToAutoPreviewable(_ inheritanceClause: InheritanceClauseSyntax?) -> Bool {
        inheritanceClause?.inheritedTypes.contains { inheritedType in
            lastComponent(of: inheritedType.type.trimmedDescription) == "AutoPreviewable"
        } ?? false
    }

    private func lastComponent(of qualifiedName: String) -> String {
        qualifiedName.split(separator: ".").last.map(String.init) ?? qualifiedName
    }

    /// Spellings differing only in backticks name the same type.
    private static func matchKey(for qualifiedName: String) -> String {
        qualifiedName.replacing("`", with: "")
    }
}
