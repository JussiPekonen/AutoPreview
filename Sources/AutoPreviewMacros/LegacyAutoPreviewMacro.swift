import SwiftSyntax
import SwiftSyntaxMacros

/// The legacy implementation of `@AutoPreview`: expands to a
/// `PreviewProvider` struct built on `AutoPreviewable.autoPreview()`,
/// always as a *peer* declaration inserted right after the struct or
/// extension `@AutoPreview` is attached to, never inside its body.
///
/// `AutoPreviewMacro` calls `peerDeclarations(forType:attachedTo:in:)`
/// from the `#else` branch of its `#if swift(>=6.4)` block, so this one is
/// only ever live on toolchains below that language version.
///
/// Not wired up to any public `macro` declaration on its own.
/// `AutoPreviewMacro` is what `@AutoPreview` actually expands through.
/// This type still conforms to `PeerMacro` in full — including its own
/// argument parsing and diagnostics via `AutoPreviewMacroArgument` — so it
/// can be exercised on its own (e.g. in `assertMacroExpansion`)
/// independently of `AutoPreviewMacro`.
public struct LegacyAutoPreviewMacro: PeerMacro, Sendable {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let typeName = AutoPreviewMacroArgument.name(of: declaration, in: context) else {
            return []
        }

        return peerDeclarations(forType: typeName, attachedTo: declaration, in: context)
    }

    /// The `PreviewProvider` struct to insert after `declaration`.
    /// `AutoPreviewMacro` calls this directly (rather than
    /// `expansion(of:providingPeersOf:in:)`) once it has parsed the
    /// attachment itself, so a malformed one is only ever diagnosed once.
    ///
    /// `@AutoPreview` declares its peer as `names: suffixed(_Previews)`.
    /// Peer macros may not introduce arbitrary names at global scope, and
    /// `suffixed` only covers names derived from the attached
    /// declaration's *own* name, so:
    ///
    /// - A struct gets `<name>_Previews`, where `<name>` is its bare
    ///   identifier — `` `class` `` gets `class_Previews`, not
    ///   `` `class`_Previews ``. That is always a valid identifier unless
    ///   the struct itself is a raw identifier (`` `My View` ``), in which
    ///   case the generated name needs backticks too. A nested struct
    ///   (`enum Feature { struct GreetingCard }`) gets the same name, with
    ///   no prefix from the enclosing type, inserted right after it inside
    ///   `Feature`.
    /// - An extension has no name of its own for `suffixed` to cover, so
    ///   its struct gets a compiler-generated unique name instead (based
    ///   on `<super>_<sub>_PreviewProvider` or `<name>_Previews`), which
    ///   is allowed for any peer. Since `autoPreview()` sets each
    ///   preview's display name itself, the struct's name never shows up
    ///   in Xcode's canvas anyway.
    static func peerDeclarations(
        forType typeName: String,
        attachedTo declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) -> [DeclSyntax] {
        if let extensionDecl = declaration.as(ExtensionDeclSyntax.self) {
            let uniqueName = context.makeUniqueName(uniqueNameHint(for: extensionDecl.extendedType))
            return [previewProvider(named: uniqueName.text, forType: typeName)]
        }

        guard let identifier = declaration.as(StructDeclSyntax.self)?.name.identifier else {
            return []
        }
        let structName = AutoPreviewMacroArgument.declarationName("\(identifier.name)_Previews")
        return [previewProvider(named: structName, forType: typeName)]
    }

    private static func previewProvider(named structName: String, forType typeName: String) -> DeclSyntax {
        """
        struct \(raw: structName): PreviewProvider {
            static var previews: some View {
                \(raw: typeName).autoPreview()
            }
        }
        """
    }

    /// The readable part of an extension's unique struct name:
    /// `<super>_<sub>_PreviewProvider` for a qualified extended type,
    /// `<name>_Previews` for a plain one, or an escaped form of the whole
    /// spelling if it isn't made of plain identifiers (e.g. `[MyView]`,
    /// or a raw identifier like `` `My View` ``).
    static func uniqueNameHint(for extendedType: TypeSyntax) -> String {
        if let components = nameComponents(of: extendedType) {
            let hint = components.count > 1
                ? "\(components.joined(separator: "_"))_PreviewProvider"
                : "\(components.joined())_Previews"
            if hint.isValidSwiftIdentifier(for: .variableName) {
                return hint
            }
        }
        return "\(AutoPreviewMacroArgument.sanitizedIdentifier(from: extendedType.trimmedDescription))_Previews"
    }

    /// The identifiers making up a type's spelling, without backticks or
    /// generic arguments: `["Feature", "GreetingCard"]` for
    /// `Feature.GreetingCard` or `` Feature.`GreetingCard` ``,
    /// `["Wrapper"]` for `Wrapper<GreetingCard>`. `nil` for any other
    /// spelling (e.g. sugar like `[GreetingCard]`), which has no such
    /// identifiers.
    private static func nameComponents(of type: TypeSyntax) -> [String]? {
        if let identifierType = type.as(IdentifierTypeSyntax.self) {
            return [identifierType.name.identifier?.name ?? identifierType.name.text]
        }
        if let memberType = type.as(MemberTypeSyntax.self), let base = nameComponents(of: memberType.baseType) {
            return base + [memberType.name.identifier?.name ?? memberType.name.text]
        }
        return nil
    }
}
