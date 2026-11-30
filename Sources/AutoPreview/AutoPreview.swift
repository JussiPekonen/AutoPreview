/// Generates previews for a type conforming to `AutoPreviewable`.
///
/// Usage:
///
///     @AutoPreview
///     struct MyView: View, AutoPreviewable {
///         ...
///     }
///
/// expands — as a peer declaration alongside `MyView`, in the same scope,
/// never inlined into its body — to exactly one of the following, chosen
/// by the Swift language version the `AutoPreviewMacros` compiler plugin
/// itself was built with:
///
/// On Swift 6.4 or newer:
///
///     @available(iOS 26.0, macOS 27.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
///     #Preview("MyView", arguments: MyView.previewData) { item in
///         MyView.previewBuilder(data: item.data)
///     }
///
/// Below Swift 6.4:
///
///     struct MyView_Previews: PreviewProvider {
///         static var previews: some View {
///             MyView.autoPreview()
///         }
///     }
///
/// `@AutoPreview` can be attached to a struct declaration — or to an
/// `extension` of a struct declaring its `AutoPreviewable` conformance
/// instead, if that's where `previewData`/`previewBuilder(data:)` are
/// actually implemented:
///
///     @AutoPreview
///     extension MyView: AutoPreviewable {
///         ...
///     }
///
/// Either way, the generated code is inserted right *after* the struct or
/// extension, never inside its body. Attaching it to anything else (a
/// class, enum, actor, or a non-type declaration) is a compile error.
///
/// Unlike a freestanding macro, an attached one has no generic parameter
/// to additionally constrain to `AutoPreviewable` — attaching it to a
/// struct (or extension) that doesn't conform simply fails to compile once
/// the generated code above references
/// `previewData`/`previewBuilder(data:)` on it.
///
/// Below Swift 6.4, a nested struct's `PreviewProvider` is named after the
/// struct alone, with no prefix from the enclosing type
/// (`Feature.MyView` gets `MyView_Previews`, declared right after it
/// inside `Feature`). The `PreviewProvider` struct generated after an
/// extension gets a compiler-generated unique name rather than
/// `MyView_Previews`: a declaration generated at file scope can only be
/// named after the declaration it's attached to, and an extension has no
/// name of its own.
@attached(peer, names: suffixed(_Previews))
public macro AutoPreview() =
    #externalMacro(
        module: "AutoPreviewMacros",
        type: "AutoPreviewMacro"
    )
