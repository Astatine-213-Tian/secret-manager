enum Layout {
    static let windowWidth = 1120.0
    static let windowHeight = 720.0
    static let sidebarWidth = 220.0
    static let listMinWidth = 280.0
    static let listWidth = 330.0
    static let listMaxWidth = 440.0
    /// How wide a Secret's cards grow before the pane leaves space beside them.
    static let detailWidth = 600.0
    /// Below this the list gives up width first.
    static let detailMinWidth = 400.0
    /// What the window's own width leaves the detail pane, so the three
    /// columns ask for no more than the window has.
    static let detailColumnWidth = windowWidth - sidebarWidth - listWidth
    static let gateWidth = 640.0
    static let sheetWidth = 500.0
    static let confirmWidth = 440.0
    static let confirmTile = 40.0
    /// How tall a sheet's fields grow before they scroll, so the sheet and
    /// its buttons stay inside the window.
    static let sheetFormHeight = 470.0
    static let importSheetWidth = 560.0
    static let importListHeight = 280.0
    static let searchWidth = 580.0
    static let searchFieldHeight = 52.0
    /// Fixed, so the sheet keeps its size as the text finds more or less.
    static let searchResultsHeight = 336.0
    static let searchHintsHeight = 36.0
    static let searchPadding = 18.0
    static let searchRow = 38.0
    static let searchTile = 24.0
    static let spacing = 12.0
    static let sectionSpacing = 18.0
    static let panePadding = 24.0
    static let cornerRadius = 8.0
    static let controlHeight = 30.0
    static let controlRadius = 8.0
    static let controlPadding = 14.0
    static let iconButton = 28.0
    /// Brings the detail pane's toolbar buttons in to the edge of its cards.
    static let toolbarInset = 16.0
    static let fieldPadding = 10.0
    /// Above and below a line of a field that grows with its text.
    static let fieldLinePadding = 7.0
    /// Around the button a field holds at its end.
    static let fieldButtonInset = 1.0
    static let focusWidth = 1.5
    static let focusGlow = 0.28
    static let segmentInset = 2.0
    static let segmentMinPadding = 6.0
    static let cardRadius = 12.0
    static let cardPadding = 14.0
    static let labelSpacing = 3.0
    static let rowPadding = 4.0
    static let rowTile = 32.0
    static let headerTile = 54.0
    /// The field a header's title turns into while it is being changed.
    static let titleFieldHeight = 46.0
    /// A tile's corner radius and glyph, as parts of its side.
    static let tileRounding = 0.26
    static let tileGlyph = 0.5
    static let badgePadding = 2.0
    static let keycapRadius = 5.0
    /// The label beside a field that shares its row.
    static let fieldLabelWidth = 72.0
    static let dropZonePadding = 30.0
    static let dropBorderWidth = 3.0
    /// How many lines of a shown value fit before it is cut in the middle.
    static let valueLines = 6
}
