import Foundation

/// The look of a standard row, chosen per row (OWN1108, the owner's reference screen): a slider in its
/// own capsule with an icon at each end, a choice shown as its value with Telegram's ⇅ arrows. Only the
/// list item changes — the row kind, its binding, the drafts of a dragged slider, the navbar reset,
/// «Нужен перезапуск» and search work as for any `.slider` / `.choice`.
///
/// Register from a feature's `register()` (main thread, before the menu opens); the screens read it
/// on the main thread.
public enum GGMenuRowStyle {
    public struct CapsuleSlider {
        public let leftIcon: GGMenuIcon
        public let rightIcon: GGMenuIcon
        /// No title and value above the capsule: the icons and the section's footer say what it is
        /// (the row's title is still searched and read by VoiceOver).
        public let hidesTitle: Bool

        public init(leftIcon: GGMenuIcon, rightIcon: GGMenuIcon, hidesTitle: Bool = false) {
            self.leftIcon = leftIcon
            self.rightIcon = rightIcon
            self.hidesTitle = hidesTitle
        }
    }

    private static var capsuleSliders: [String: CapsuleSlider] = [:]
    private static var optionArrowRows = Set<String>()

    /// The `.slider` row `rowId` is drawn as a capsule (`GGCapsuleSliderItem`).
    public static func register(capsuleSlider style: CapsuleSlider, forRow rowId: String) {
        GGMenuRowStyle.capsuleSliders[rowId] = style
    }

    /// The `.choice` row `rowId` shows its value in grey with ⇅ instead of an accent label.
    public static func registerOptionArrows(forRow rowId: String) {
        GGMenuRowStyle.optionArrowRows.insert(rowId)
    }

    static func capsuleSlider(forRow rowId: String) -> CapsuleSlider? {
        return GGMenuRowStyle.capsuleSliders[rowId]
    }

    static func usesOptionArrows(forRow rowId: String) -> Bool {
        return GGMenuRowStyle.optionArrowRows.contains(rowId)
    }
}
