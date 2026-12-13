import SwiftUI

/// Subtle monochrome platform glyph for reel cards and detail headers.
public struct PlatformIconView: View {
    public let platform: String
    public var size: CGFloat = 15
    public var tint: Color = NeoBrutalTheme.muted

    public init(platform: String, size: CGFloat = 15, tint: Color = NeoBrutalTheme.muted) {
        self.platform = platform
        self.size = size
        self.tint = tint
    }

    private var normalizedPlatform: String {
        platform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var body: some View {
        Group {
            switch normalizedPlatform {
            case "instagram":
                instagramIcon
            case "tiktok":
                tiktokIcon
            case "youtube":
                Image(systemName: "play.rectangle.fill")
                    .resizable()
                    .scaledToFit()
            case "facebook", "fb":
                facebookIcon
            case "x", "twitter":
                xIcon
            case "threads":
                Image(systemName: "at")
                    .resizable()
                    .scaledToFit()
            case "linkedin":
                linkedinIcon
            default:
                Image(systemName: "globe")
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .foregroundStyle(tint)
        .accessibilityLabel(platform.capitalized)
    }

    private var instagramIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .stroke(tint, lineWidth: max(1.25, size * 0.11))
            Circle()
                .stroke(tint, lineWidth: max(1.25, size * 0.11))
                .frame(width: size * 0.44, height: size * 0.44)
            Circle()
                .fill(tint)
                .frame(width: size * 0.14, height: size * 0.14)
                .offset(x: size * 0.25, y: -size * 0.25)
        }
    }

    private var tiktokIcon: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            var path = Path()
            // Stem + top flag + bottom hook
            path.move(to: CGPoint(x: w * 0.58, y: h * 0.10))
            path.addLine(to: CGPoint(x: w * 0.58, y: h * 0.68))
            path.addArc(
                center: CGPoint(x: w * 0.40, y: h * 0.68),
                radius: w * 0.18,
                startAngle: .degrees(0),
                endAngle: .degrees(260),
                clockwise: false
            )
            var flag = Path()
            flag.move(to: CGPoint(x: w * 0.58, y: h * 0.10))
            flag.addQuadCurve(
                to: CGPoint(x: w * 0.86, y: h * 0.34),
                control: CGPoint(x: w * 0.64, y: h * 0.30)
            )
            let strokeStyle = StrokeStyle(lineWidth: max(1.5, w * 0.13), lineCap: .round, lineJoin: .round)
            context.stroke(path, with: .color(tint), style: strokeStyle)
            context.stroke(flag, with: .color(tint), style: strokeStyle)
        }
    }

    private var xIcon: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            var p = Path()
            p.move(to: CGPoint(x: w * 0.16, y: h * 0.16))
            p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.84))
            p.move(to: CGPoint(x: w * 0.84, y: h * 0.16))
            p.addLine(to: CGPoint(x: w * 0.16, y: h * 0.84))
            context.stroke(
                p,
                with: .color(tint),
                style: StrokeStyle(lineWidth: max(1.5, w * 0.13), lineCap: .round)
            )
        }
    }

    private var facebookIcon: some View {
        ZStack {
            Circle()
                .stroke(tint, lineWidth: max(1.25, size * 0.11))
            Text("f")
                .font(.system(size: size * 0.72, weight: .heavy, design: .rounded))
                .foregroundStyle(tint)
                .offset(y: size * 0.04)
        }
    }

    private var linkedinIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .stroke(tint, lineWidth: max(1.25, size * 0.11))
            Text("in")
                .font(.system(size: size * 0.52, weight: .heavy, design: .rounded))
                .foregroundStyle(tint)
        }
    }
}
