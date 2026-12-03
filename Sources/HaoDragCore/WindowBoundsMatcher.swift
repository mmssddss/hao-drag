import CoreGraphics
import Foundation

/// 用于在兜底路径中将 CGWindowList 的窗口矩形与 AXWindows 列表做容差匹配。
public struct WindowCandidate: Equatable, Sendable {
    public let index: Int
    public let frame: CGRect
    public let title: String?

    public init(index: Int, frame: CGRect, title: String? = nil) {
        self.index = index
        self.frame = frame
        self.title = title
    }
}

public enum WindowBoundsMatcher {
    /// 根据位置、尺寸和可选标题，从候选 AX 窗口中找出最匹配的目标索引。
    /// 替代原版 `x.y.w.h` 字符串拼接比对，能容忍小数像素与细微阴影/边框差异。
    public static func bestMatchIndex(
        targetFrame: CGRect,
        targetTitle: String? = nil,
        candidates: [WindowCandidate],
        tolerance: CGFloat = 4.0
    ) -> Int? {
        let normalizedTargetTitle = targetTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        var best: (index: Int, score: CGFloat)?

        for candidate in candidates {
            let dx = abs(candidate.frame.origin.x - targetFrame.origin.x)
            let dy = abs(candidate.frame.origin.y - targetFrame.origin.y)
            let dw = abs(candidate.frame.size.width - targetFrame.size.width)
            let dh = abs(candidate.frame.size.height - targetFrame.size.height)

            let maxError = max(max(dx, dy), max(dw, dh))
            guard maxError <= tolerance else { continue }

            // 总几何误差，越小越好
            var score = dx + dy + dw + dh

            // 如果标题均非空且一致，给予优先加权（处理完全重叠且同尺寸的多窗口）
            if let t1 = normalizedTargetTitle, !t1.isEmpty,
               let t2 = candidate.title?.trimmingCharacters(in: .whitespacesAndNewlines), !t2.isEmpty,
               t1 == t2 {
                score -= 1000
            }

            if let currentBest = best {
                if score < currentBest.score {
                    best = (candidate.index, score)
                }
            } else {
                best = (candidate.index, score)
            }
        }

        return best?.index
    }
}
