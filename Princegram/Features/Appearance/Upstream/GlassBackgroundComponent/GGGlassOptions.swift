// Compiled into GlassBackgroundComponent (filegroup //Princegram/Features/Appearance:GlassBackgroundSources).
// «Жидкое стекло» (OWN1108; colour, style, rounding, press and blur since 2026-11-09): which glass the views
// are made of, and how a glass view is drawn while «Как в системе» is off. With the settings at their
// defaults every helper answers exactly what upstream does.

import Foundation
import UIKit
import Display
import GGAppearanceSettings

extension GlassBackgroundView {
    /// Telegram's own glass instead of the system's: the debug switch (`useCustomGlassImpl`) or
    /// «Стекло: Telegram». The kind is the launch's (`GGGlassRuntime`): views and the containers
    /// that merge them must agree, so a change applies after a restart.
    static var ggUsesCustomGlass: Bool {
        return GlassBackgroundView.useCustomGlassImpl || GGGlassRuntime.usesTelegramGlass
    }
}

/// The glass settings a view is drawn with now: one lock-protected load per `update`.
func ggGlassAppearance() -> GGGlassAppearance {
    return GGAppearanceSnapshot.current.glass
}

/// The tint of a neutral glass (`.panel`, and `.untinted` — Telegram 13.2's tab bar and bar buttons) with
/// «Прозрачность», «Вид» and «Цвет». Explicit tints (accent buttons, clear glass over media) stay as their
/// owner asked.
func ggGlassTint(_ tintColor: GlassBackgroundView.TintColor, glass: GGGlassAppearance, isDark: Bool, isNative: Bool) -> GlassBackgroundView.TintColor {
    switch tintColor.kind {
    case .panel, .untinted:
        break
    case .clear, .custom:
        return tintColor
    }
    guard glass.adjustsTint else {
        return tintColor
    }
    let isUntinted: Bool
    if case .untinted = tintColor.kind {
        isUntinted = true
    } else {
        isUntinted = false
    }

    // The neutral base at the chosen transparency (0.5 = Telegram's own).
    let transparency = CGFloat(min(1.0, max(0.0, glass.transparency)))
    var style: GlassBackgroundView.TintColor.CustomStyle = glass.isClear ? .clear : .default
    var base: UIColor
    if transparency >= 0.999 {
        // Fully clear: the clear glass, no tint.
        style = .clear
        base = UIColor(white: isDark ? 0.0 : 1.0, alpha: isNative ? 0.0 : 0.05)
    } else if transparency < 0.5 {
        // More opaque than Telegram's: towards a nearly solid panel.
        let fraction = (0.5 - transparency) / 0.5
        if isNative {
            base = isDark ? UIColor(white: 0.08, alpha: 0.8 * fraction) : UIColor(white: 1.0, alpha: 0.1 + (0.85 - 0.1) * fraction)
        } else {
            base = isDark ? UIColor(white: 0.11, alpha: 0.85 + (0.97 - 0.85) * fraction) : UIColor(white: 1.0, alpha: 0.7 + (0.95 - 0.7) * fraction)
        }
    } else {
        // Telegram's or more transparent: the tint fades out.
        let fraction = (transparency - 0.5) / 0.5
        if isNative {
            let telegramAlpha: CGFloat = isUntinted ? 0.0 : (isDark ? 0.025 : 0.1)
            base = UIColor(white: 1.0, alpha: telegramAlpha * (1.0 - fraction))
        } else {
            let upstreamAlpha: CGFloat = isDark ? 0.85 : 0.7
            base = UIColor(white: isDark ? 0.11 : 1.0, alpha: upstreamAlpha + (0.12 - upstreamAlpha) * fraction)
        }
    }

    // The colour of one's own, laid over the base.
    if let rgb = glass.tintRGB, glass.tintIntensity > 0.001 {
        let maxAlpha: CGFloat = isNative ? 0.75 : 0.85
        let color = UIColor(rgb: rgb).withAlphaComponent(maxAlpha * CGFloat(min(1.0, glass.tintIntensity)))
        base = ggGlassComposite(color, over: base)
    }
    return GlassBackgroundView.TintColor(kind: .custom(style: style, color: base), innerColor: tintColor.innerColor, innerInset: tintColor.innerInset)
}

/// The glass's shape with «Скругление»: every corner at the chosen share of what its owner gave it.
func ggGlassShape(_ shape: GlassBackgroundView.Shape, glass: GGGlassAppearance) -> GlassBackgroundView.Shape {
    guard glass.adjustsShape else {
        return shape
    }
    let factor = CGFloat(max(0.0, min(1.0, glass.cornerFactor)))
    switch shape {
    case let .roundedRect(cornerRadius):
        return .roundedRect(cornerRadius: cornerRadius * factor)
    case let .customRoundedRect(cornerRadii):
        return .customRoundedRect(cornerRadii: GlassBackgroundView.CornerRadii(topLeft: cornerRadii.topLeft * factor, topRight: cornerRadii.topRight * factor, bottomLeft: cornerRadii.bottomLeft * factor, bottomRight: cornerRadii.bottomRight * factor))
    }
}

/// `top` over `bottom` (source-over), as one colour: the system's glass takes a single tint colour.
private func ggGlassComposite(_ top: UIColor, over bottom: UIColor) -> UIColor {
    var tr: CGFloat = 0.0, tg: CGFloat = 0.0, tb: CGFloat = 0.0, ta: CGFloat = 0.0
    var br: CGFloat = 0.0, bg: CGFloat = 0.0, bb: CGFloat = 0.0, ba: CGFloat = 0.0
    if !top.getRed(&tr, green: &tg, blue: &tb, alpha: &ta) {
        return top
    }
    if !bottom.getRed(&br, green: &bg, blue: &bb, alpha: &ba) {
        return top
    }
    let alpha = ta + ba * (1.0 - ta)
    if alpha <= 0.0001 {
        return UIColor(white: 0.0, alpha: 0.0)
    }
    func channel(_ t: CGFloat, _ b: CGFloat) -> CGFloat {
        return (t * ta + b * ba * (1.0 - ta)) / alpha
    }
    return UIColor(red: channel(tr, br), green: channel(tg, bg), blue: channel(tb, bb), alpha: alpha)
}
