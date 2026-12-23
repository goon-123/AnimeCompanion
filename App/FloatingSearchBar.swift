import SwiftUI
import AnimeCore

/// A glass search field that stays near the top of a large collection. Scrolling
/// down folds it into a magnifying glass, so covers stay in view; scrolling up
/// or tapping it brings it back. Grid size and grid or list sit beside it.
///
/// It takes a fixed strip above the first row, so it never covers a card at
/// rest, and folding it doesn't move the page.
struct FloatingSearchBar<Controls: View>: View {
    @Binding var text: String
    let prompt: String
    /// The page was scrolled down.
    let folded: Bool
    var submit: () -> Void = {}
    @ViewBuilder let controls: () -> Controls
    @FocusState private var focused: Bool
    @State private var opened = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A search being typed or shown always keeps its field.
    private var closed: Bool { folded && !focused && !opened && text.isEmpty }

    var body: some View {
        HStack(spacing: 8) {
            if closed {
                Spacer(minLength: 0)
                Button(action: open) {
                    Image(systemName: "magnifyingglass").font(.body.weight(.semibold))
                        .frame(width: 44, height: 44).contentShape(Circle())
                }
                .buttonStyle(.plain).floatingHeaderGlass(in: Circle())
                .accessibilityLabel(prompt).accessibilityIdentifier("floating-search-open")
                .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField(prompt, text: $text)
                        .focused($focused).submitLabel(.search).autocorrectionDisabled()
                        .onSubmit { submit(); focused = false }
                        .accessibilityIdentifier("floating-search-field")
                    if !text.isEmpty || focused {
                        Button {
                            if text.isEmpty { focused = false } else { text = "" }
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 32, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(text.isEmpty ? "Close search" : "Clear search").accessibilityIdentifier("floating-search-clear")
                    }
                }
                .padding(.leading, 14).padding(.trailing, text.isEmpty && !focused ? 14 : 6)
                .frame(height: 44)
                .contentShape(Capsule())
                .onTapGesture { focused = true }
                .floatingHeaderGlass(in: Capsule())
                .transition(.opacity)
                if !focused {
                    controls()
                        .padding(.horizontal, 6).frame(height: 44)
                        .floatingHeaderGlass(in: Capsule())
                        .transition(.opacity)
                }
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(maxWidth: 1180).frame(maxWidth: .infinity)
        .animation(.snappy(duration: reduceMotion ? 0.12 : 0.26), value: closed)
        .animation(.snappy(duration: reduceMotion ? 0.12 : 0.2), value: focused)
        .onChange(of: folded) { _, now in if !now { opened = false } }
        .onChange(of: focused) { _, now in if !now { opened = false } }
    }
    private func open() {
        opened = true
        // The field exists on the next update.
        Task { @MainActor in focused = true }
    }
}

extension View {
    /// Puts a `FloatingSearchBar` over the top of this scrolling page. The page
    /// reports its scrolling with `SeriesScrollTitleObserver` in its content.
    func floatingSearch<Controls: View>(text: Binding<String>, prompt: String, folded: Bool, submit: @escaping () -> Void = {},
                                        @ViewBuilder controls: @escaping () -> Controls) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            FloatingSearchBar(text: text, prompt: prompt, folded: folded, submit: submit, controls: controls)
        }
    }
}

/// Titles per row and a grid-or-list switch, small enough to share a line with search.
struct SeriesCompactLayoutControl: View {
    private var layout: SeriesLayoutChoice
    private let collection: SeriesCollection
    private let identifier: String
    private let columnsIdentifier: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(_ collection: SeriesCollection, identifier: String, columnsIdentifier: String) {
        layout = SeriesLayoutChoice(collection)
        self.collection = collection; self.identifier = identifier; self.columnsIdentifier = columnsIdentifier
    }
    var body: some View {
        HStack(spacing: 2) {
            if layout.isGrid { SeriesGridSizeMenu(collection, identifier: columnsIdentifier) }
            Button {
                withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.28)) { layout.binding.wrappedValue = layout.isGrid ? .list : .grid }
            } label: {
                Image(systemName: layout.isGrid ? "list.bullet" : "square.grid.2x2").font(.subheadline.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(layout.isGrid ? "Show as list" : "Show as grid").accessibilityIdentifier(identifier)
        }
    }
}
