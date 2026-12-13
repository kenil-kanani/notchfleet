import CoreGraphics

/// Where Peek sits on a screen.
///
/// The notch is a camera housing with no pixels, so nothing can be drawn inside it. On a
/// screen with a notch, Peek lives in a black "wing" that extends the notch to the right,
/// with the eyes 8 pt past the notch's edge. The wing reaches a little under the notch so
/// the two read as one shape. On a screen without a notch, Peek hangs from the top center
/// in a small tab of its own.
public struct NotchLayout: Hashable, Sendable {
    /// How far the wing extends past the notch's right edge.
    public static let wingWidth: CGFloat = 36
    /// The gap between the notch's right edge and the eyes.
    public static let eyeGap: CGFloat = 8
    /// How far the wing reaches under the notch, past the notch's rounded corner.
    public static let notchOverlap: CGFloat = 14
    /// The width of the tab on a screen without a notch.
    public static let tabWidth: CGFloat = 52
    /// The menu bar height to assume when the menu bar is hidden.
    public static let fallbackMenuBarHeight: CGFloat = 24

    /// Whether the screen has a notch.
    public let hasNotch: Bool
    /// The notch, in global screen coordinates (origin at the bottom left), if there is one.
    public let notchFrame: CGRect?
    /// The window frame for Peek, in global screen coordinates.
    public let frame: CGRect
    /// The top-left corner of the eye box inside `frame`, with y pointing down.
    public let eyesOrigin: CGPoint
    /// The radius of the bottom-left corner of Peek's black shape.
    public let bottomLeftRadius: CGFloat
    /// The radius of the bottom-right corner of Peek's black shape.
    public let bottomRightRadius: CGFloat

    /// Works out the layout from what `NSScreen` reports.
    ///
    /// - Parameters:
    ///   - screenFrame: The screen's frame.
    ///   - safeAreaTop: The screen's top safe area inset, which is the notch's height.
    ///   - leftAreaWidth: The width of the menu bar area left of the notch, or `nil` without a notch.
    ///   - rightAreaWidth: The width of the menu bar area right of the notch, or `nil` without a notch.
    ///   - menuBarHeight: The menu bar's height. Used only on screens without a notch.
    public init(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        leftAreaWidth: CGFloat?,
        rightAreaWidth: CGFloat?,
        menuBarHeight: CGFloat
    ) {
        if let left = leftAreaWidth, let right = rightAreaWidth,
            safeAreaTop > 0, left > 0, right > 0, left + right < screenFrame.width
        {
            let notch = CGRect(
                x: screenFrame.minX + left,
                y: screenFrame.maxY - safeAreaTop,
                width: screenFrame.width - left - right,
                height: safeAreaTop
            )
            hasNotch = true
            notchFrame = notch
            frame = CGRect(
                x: notch.maxX - Self.notchOverlap,
                y: notch.minY,
                width: Self.notchOverlap + Self.wingWidth,
                height: notch.height
            )
            eyesOrigin = CGPoint(
                x: Self.notchOverlap + Self.eyeGap,
                y: ((notch.height - PeekEyes.size.height) / 2).rounded()
            )
            bottomLeftRadius = 0
            bottomRightRadius = 12
        } else {
            let height = menuBarHeight > 0 ? menuBarHeight : Self.fallbackMenuBarHeight
            hasNotch = false
            notchFrame = nil
            frame = CGRect(
                x: (screenFrame.midX - Self.tabWidth / 2).rounded(),
                y: screenFrame.maxY - height,
                width: Self.tabWidth,
                height: height
            )
            eyesOrigin = CGPoint(
                x: (Self.tabWidth - PeekEyes.size.width) / 2,
                y: ((height - PeekEyes.size.height) / 2).rounded()
            )
            bottomLeftRadius = 10
            bottomRightRadius = 10
        }
    }
}
