import Foundation
import UIKit
import Display

private var vgIconCache: [String: UIImage] = [:]

/// A settings icon in Telegram's style: a white SF Symbol on a coloured rounded square, 30×30 pt.
func vgIconImage(_ icon: VGIcon) -> UIImage? {
    let cacheKey = "\(icon.symbol)#\(icon.color)"
    if let cached = vgIconCache[cacheKey] {
        return cached
    }
    let size = CGSize(width: 30.0, height: 30.0)
    let renderer = UIGraphicsImageRenderer(size: size)
    let image = renderer.image { _ in
        let rect = CGRect(origin: CGPoint(), size: size)
        UIColor(rgb: icon.color).setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: 7.0).fill()

        let configuration = UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold)
        if let symbol = UIImage(systemName: icon.symbol, withConfiguration: configuration)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
            let symbolSize = symbol.size
            let symbolRect = CGRect(
                x: floor((size.width - symbolSize.width) / 2.0),
                y: floor((size.height - symbolSize.height) / 2.0),
                width: symbolSize.width,
                height: symbolSize.height
            )
            symbol.draw(in: symbolRect)
        }
    }
    vgIconCache[cacheKey] = image
    return image
}

/// The icon of the "Венграм" row in Telegram's own settings.
public func venggramSettingsIcon() -> UIImage? {
    return vgIconImage(VGIcon(symbol: "sparkles", color: 0x7E57FF))
}
