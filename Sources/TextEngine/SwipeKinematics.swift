import Foundation
import CoreGraphics

/// Extracts mobile-grade kinematic swipe features (`seqLen x 6`: `u, v, tangentX,
/// tangentY, speedNorm, curvatureNorm`) matching the CoreML `SwipeCTC` training pipeline.
public enum SwipeKinematics {
    public static let sequenceLength = 48
    public static let featureChannels = 6

    public struct Features: Sendable {
        /// Row-major `[sequenceLength * featureChannels]` float buffer for CoreML `(1, 48, 6)`.
        public let tensorData: [Float]
        public let u: [Float]
        public let v: [Float]
        public let speed: [Float]
        public let curvature: [Float]
    }

    public static func extractFeatures(
        from samples: [TimedTouchSample],
        splitY: Double,
        seqLen: Int = sequenceLength
    ) -> Features {
        let kbSamples = samples.map { sample -> (u: Double, v: Double, t: TimeInterval) in
            let uv = KeyboardLayout.toKeyboardSpace(trackpadX: sample.x, trackpadY: sample.y, splitY: splitY)
            return (Double(uv.x), Double(uv.y), sample.timestamp)
        }
        return extractFeaturesFromKeyboardSpace(kbSamples, seqLen: seqLen)
    }

    public static func extractFeaturesFromKeyboardSpace(
        _ points: [(u: Double, v: Double, t: TimeInterval)],
        seqLen: Int = sequenceLength
    ) -> Features {
        let nRaw = points.count
        guard nRaw > 0, seqLen > 1 else {
            return Features(
                tensorData: [Float](repeating: 0, count: seqLen * featureChannels),
                u: [Float](repeating: 0, count: seqLen),
                v: [Float](repeating: 0, count: seqLen),
                speed: [Float](repeating: 0, count: seqLen),
                curvature: [Float](repeating: 0, count: seqLen)
            )
        }

        var cumDist = [Double](repeating: 0, count: nRaw)
        var speedsRaw = [Double](repeating: 0, count: nRaw)
        if nRaw > 1 {
            for i in 1..<nRaw {
                let dx = points[i].u - points[i - 1].u
                let dy = points[i].v - points[i - 1].v
                let d = hypot(dx, dy)
                cumDist[i] = cumDist[i - 1] + d
                let dt = max(1e-4, points[i].t - points[i - 1].t)
                speedsRaw[i] = d / dt
            }
            speedsRaw[0] = speedsRaw[1] * 0.5
        }

        let sortedSpeeds = speedsRaw.sorted()
        let p90Idx = min(sortedSpeeds.count - 1, Int(Double(sortedSpeeds.count - 1) * 0.90))
        let maxSpeed = max(1e-3, sortedSpeeds[p90Idx])
        for i in 0..<nRaw {
            speedsRaw[i] = min(1.5, max(0.0, speedsRaw[i] / maxSpeed))
        }

        let totalLen = cumDist[nRaw - 1]
        var uArr = [Float](repeating: 0, count: seqLen)
        var vArr = [Float](repeating: 0, count: seqLen)
        var spdArr = [Float](repeating: 0, count: seqLen)

        if totalLen < 1e-6 {
            let u0 = Float(points[0].u)
            let v0 = Float(points[0].v)
            uArr = [Float](repeating: u0, count: seqLen)
            vArr = [Float](repeating: v0, count: seqLen)
        } else {
            var seg = 0
            for k in 0..<seqLen {
                let target = (Double(k) / Double(seqLen - 1)) * totalLen
                while seg + 1 < nRaw - 1 && cumDist[seg + 1] < target {
                    seg += 1
                }
                let d0 = cumDist[seg]
                let d1 = cumDist[seg + 1]
                let span = max(1e-9, d1 - d0)
                let t = min(1.0, max(0.0, (target - d0) / span))
                uArr[k] = Float(points[seg].u + t * (points[seg + 1].u - points[seg].u))
                vArr[k] = Float(points[seg].v + t * (points[seg + 1].v - points[seg].v))
                spdArr[k] = Float(speedsRaw[seg] + t * (speedsRaw[seg + 1] - speedsRaw[seg]))
            }
        }

        var tanX = [Float](repeating: 0, count: seqLen)
        var tanY = [Float](repeating: 0, count: seqLen)
        var angles = [Float](repeating: 0, count: seqLen)
        var curvArr = [Float](repeating: 0, count: seqLen)

        for k in 0..<seqLen {
            let k0 = max(0, k - 1)
            let k1 = min(seqLen - 1, k + 1)
            let du = Double(uArr[k1] - uArr[k0])
            let dv = Double(vArr[k1] - vArr[k0])
            let norm = hypot(du, dv)
            if norm > 1e-6 {
                tanX[k] = Float(du / norm)
                tanY[k] = Float(dv / norm)
                angles[k] = Float(atan2(dv, du))
            }
        }

        if seqLen >= 3 {
            for k in 1..<(seqLen - 1) {
                var dtheta = Double(angles[k + 1] - angles[k - 1])
                while dtheta > .pi { dtheta -= 2.0 * .pi }
                while dtheta < -.pi { dtheta += 2.0 * .pi }
                curvArr[k] = min(1.0, Float(abs(dtheta) / .pi))
            }
        }

        var tensor = [Float](repeating: 0, count: seqLen * featureChannels)
        for k in 0..<seqLen {
            let base = k * featureChannels
            tensor[base + 0] = uArr[k]
            tensor[base + 1] = vArr[k]
            tensor[base + 2] = tanX[k]
            tensor[base + 3] = tanY[k]
            tensor[base + 4] = spdArr[k]
            tensor[base + 5] = curvArr[k]
        }

        return Features(
            tensorData: tensor,
            u: uArr,
            v: vArr,
            speed: spdArr,
            curvature: curvArr
        )
    }
}
