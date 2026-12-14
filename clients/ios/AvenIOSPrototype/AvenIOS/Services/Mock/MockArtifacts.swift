import UIKit

/// Synthetic artifacts for the demo: screenshots the rate limiter agent "took", drawn at run time
/// so no image files ship with the app.
enum MockArtifacts {
    static let forRateLimiter = [
        Artifact(name: "limiter-before.png", mediaType: "image/png", caption: "Before: no limit"),
        Artifact(name: "limiter-after.png", mediaType: "image/png", caption: "After: 10 a minute"),
    ]

    static func data(for name: String) -> Data {
        let after = name.contains("after")
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 300))
        let image = renderer.image { context in
            UIColor(white: 0.13, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 480, height: 300))
            // A small bar chart: requests per minute, cut off at 10 after the change.
            let bars: [CGFloat] = after ? [10, 10, 9, 10, 10, 8, 10, 10] : [14, 22, 9, 31, 18, 26, 12, 29]
            for (index, value) in bars.enumerated() {
                let height = value * 7
                (after ? UIColor.systemGreen : UIColor.systemOrange).setFill()
                context.fill(CGRect(x: 40 + CGFloat(index) * 52, y: 260 - height, width: 32, height: height))
            }
            UIColor(white: 0.6, alpha: 1).setFill()
            context.fill(CGRect(x: 30, y: 260 - 70, width: 420, height: 1))
            let title = after ? "Requests per minute, limited" : "Requests per minute"
            title.draw(
                at: CGPoint(x: 30, y: 20),
                withAttributes: [.font: UIFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: UIColor.white])
        }
        return image.pngData() ?? Data()
    }
}
