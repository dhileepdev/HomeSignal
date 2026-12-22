import CoreGraphics

/// Spacing for HomeSignal-owned layouts, kept on the 4-point grid.
enum Space {
    static let tight: CGFloat = 4
    static let related: CGFloat = 8
    static let row: CGFloat = 12
    static let group: CGFloat = 16
    static let section: CGFloat = 24
    static let window: CGFloat = 24
}

/// Fixed dimensions are limited to windows and task sheets; content resizes.
enum Layout {
    static let sidebarMinimum: CGFloat = 180
    static let sidebarIdeal: CGFloat = 205
    static let windowMinimumWidth: CGFloat = 850
    static let windowMinimumHeight: CGFloat = 600
    static let settingsMaximumWidth: CGFloat = 680
    static let addTargetSheetWidth: CGFloat = 420
    static let chartHeight: CGFloat = 220
}

enum ShapeMetrics {
    static let surfaceRadius: CGFloat = 8
}

/// The native system accent is the only app accent color. Reachability uses
/// semantic system colors plus a visible status word and symbol.
enum ChartMetrics {
    static let lineWidth: CGFloat = 2.5
    static let failedProbeDiameter: CGFloat = 6
}
