import Foundation
import SceneKit
import simd

struct AvatarLook: Equatable {
    var family: String
    var color: String
    var accessory: String
    var delayMs: Int
}

struct SurfaceSpot {
    var position: SIMD3<Float>
    var normal: SIMD3<Float>
    var scale: Float
}

struct BodyBase {
    var family: String
    var positions: [SIMD3<Float>]
    var normals: [SIMD3<Float>]
    var indices: [Int32]
    var minX: Float
    var maxX: Float
    var minY: Float
    var maxY: Float
    var eyes: [SurfaceSpot]
    var mouth: SurfaceSpot
    var top: SIMD3<Float>
    var left: SIMD3<Float>
    var right: SIMD3<Float>
    var chin: SurfaceSpot
}

struct FamilyShape {
    let name: String
    let field: (Float, Float, Float) -> Float
    let eyeX: Float
    let eyeY: Float
    let eyeGap: Float
    let eyeScale: Float
    let mouthX: Float
    let mouthY: Float
    let mouthScale: Float
}

enum BotAvatarSDF {
    static let depth: Float = 0.86
    private static let far: Float = 5.0
    private static let steps = 26

    static let families: [String] = shapes.map(\.name)
    static let accessories: [String] = [
        "none", "beanie", "cap", "tophat", "glasses",
        "shades", "headphones", "sprout", "halo", "bowtie",
    ]

    private static let flowerLobes: [(x: Float, y: Float, r: Float)] = {
        let radii: [Float] = [0.9, 0.83, 0.9, 0.9, 0.83]
        return radii.enumerated().map { index, r in
            let angle = Float.pi / 2 + Float(index) * 2 * Float.pi / 5
            return (cos(angle) * 1.2, sin(angle) * 1.2, r)
        }
    }()

    static let shapes: [FamilyShape] = [
        FamilyShape(
            name: "circle",
            field: puffed(1.5) { x, y in hypot(x, y) },
            eyeX: 0, eyeY: 0.1, eyeGap: 0.5, eyeScale: 1,
            mouthX: 0, mouthY: -0.34, mouthScale: 1
        ),
        FamilyShape(
            name: "flower",
            field: flowerField,
            eyeX: 0, eyeY: 0.22, eyeGap: 0.5, eyeScale: 1,
            mouthX: 0, mouthY: -0.22, mouthScale: 1
        ),
        FamilyShape(
            name: "bean",
            field: puffed(0.95) { x, y in
                smoothMin(
                    segment(x, y, -0.45, 0.5, 0.45, 0.5),
                    segment(x, y, -0.45, -0.5, 0.45, -0.5),
                    0.35
                )
            },
            eyeX: 0, eyeY: 0.05, eyeGap: 0.55, eyeScale: 1,
            mouthX: 0, mouthY: -0.38, mouthScale: 0.95
        ),
        FamilyShape(
            name: "stack",
            field: puffed(0.7) { x, y in
                smoothMin(
                    smoothMin(
                        segment(x, y, -0.8, 0.9, 0.8, 0.9),
                        segment(x, y, -0.8, 0, 0.8, 0),
                        0.35
                    ),
                    segment(x, y, -0.8, -0.9, 0.8, -0.9),
                    0.35
                )
            },
            eyeX: 0, eyeY: 0, eyeGap: 0.55, eyeScale: 0.72,
            mouthX: 0, mouthY: -0.36, mouthScale: 0.8
        ),
        FamilyShape(
            name: "crown",
            field: puffed(0.8) { x, y in
                let bumps = smoothMin(
                    hypot(x + 0.75, y - 0.55),
                    smoothMin(hypot(x, y - 0.8), hypot(x - 0.75, y - 0.55), 0.2),
                    0.2
                )
                return smoothMin(box(x, y + 0.35, 0.7, 0.35), bumps, 0.3)
            },
            eyeX: 0, eyeY: -0.25, eyeGap: 0.5, eyeScale: 0.95,
            mouthX: 0, mouthY: -0.62, mouthScale: 0.9
        ),
        FamilyShape(
            name: "arch",
            field: puffed(0.9) { x, y in
                min(box(x, y + 0.5, 0.4, 0.5), hypot(x, y) - 0.4)
            },
            eyeX: 0, eyeY: -0.15, eyeGap: 0.5, eyeScale: 1,
            mouthX: 0, mouthY: -0.56, mouthScale: 0.95
        ),
        FamilyShape(
            name: "hexagon",
            field: puffed(0.9) { x, y in hexagon(x, y, 0.5) },
            eyeX: 0, eyeY: 0, eyeGap: 0.52, eyeScale: 1,
            mouthX: 0, mouthY: -0.42, mouthScale: 0.95
        ),
        FamilyShape(
            name: "triangle",
            field: puffed(0.8) { x, y in triangle(x, y, 0.62) },
            eyeX: 0, eyeY: -0.2, eyeGap: 0.42, eyeScale: 0.85,
            mouthX: 0, mouthY: -0.56, mouthScale: 0.85
        ),
        FamilyShape(
            name: "square",
            field: puffed(0.95) { x, y in box(x, y, 0.5, 0.5) },
            eyeX: 0, eyeY: 0, eyeGap: 0.55, eyeScale: 1,
            mouthX: 0, mouthY: -0.44, mouthScale: 0.95
        ),
        FamilyShape(
            name: "quarter",
            field: puffed(1.15) { x, y in
                smoothMax(
                    hypot(x - 0.34, y + 0.34) - 0.8,
                    smoothMax(x - 0.34, -0.34 - y, 0.5),
                    0.5
                )
            },
            eyeX: -0.12, eyeY: 0.12, eyeGap: 0.5, eyeScale: 1,
            mouthX: -0.12, mouthY: -0.32, mouthScale: 0.95
        ),
        FamilyShape(
            name: "capsule",
            field: puffed(0.95) { x, y in segment(x, y, -0.7, 0, 0.7, 0) },
            eyeX: 0, eyeY: 0, eyeGap: 0.6, eyeScale: 0.92,
            mouthX: 0, mouthY: -0.36, mouthScale: 0.9
        ),
        FamilyShape(
            name: "diamond",
            field: puffed(0.8) { x, y in rhombus(x, y, 0.8, 0.8) },
            eyeX: 0, eyeY: -0.02, eyeGap: 0.42, eyeScale: 0.85,
            mouthX: 0, mouthY: -0.44, mouthScale: 0.82
        ),
    ]

    static func shape(named name: String) -> FamilyShape {
        shapes.first { $0.name == name } ?? shapes[0]
    }

    private static func smoothMin(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }

    private static func smoothMax(_ a: Float, _ b: Float, _ k: Float) -> Float {
        -smoothMin(-a, -b, k)
    }

    private static func segment(
        _ px: Float, _ py: Float,
        _ ax: Float, _ ay: Float,
        _ bx: Float, _ by: Float
    ) -> Float {
        let pax = px - ax
        let pay = py - ay
        let bax = bx - ax
        let bay = by - ay
        let h = min(1, max(0, (pax * bax + pay * bay) / (bax * bax + bay * bay)))
        return hypot(pax - bax * h, pay - bay * h)
    }

    private static func box(_ px: Float, _ py: Float, _ hx: Float, _ hy: Float) -> Float {
        let dx = abs(px) - hx
        let dy = abs(py) - hy
        return hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0)
    }

    private static func hexagon(_ px: Float, _ py: Float, _ radius: Float) -> Float {
        let kx: Float = -0.866025404
        let ky: Float = 0.5
        let kz: Float = 0.577350269
        let x = abs(px)
        let y = abs(py)
        let fold = 2 * min(kx * x + ky * y, 0)
        let fx = x - fold * kx
        let fy = y - fold * ky
        let cx = fx - min(max(fx, -kz * radius), kz * radius)
        let cy = fy - radius
        return hypot(cx, cy) * (cy >= 0 ? 1 : -1)
    }

    private static func triangle(_ px: Float, _ py: Float, _ radius: Float) -> Float {
        let k: Float = sqrt(3)
        let x = abs(px) - radius
        let y = py + radius / k
        let folded = x + k * y > 0
        let fx = folded ? (x - k * y) / 2 : x
        let fy = folded ? (-k * x - y) / 2 : y
        let cx = fx - min(max(fx, -2 * radius), 0)
        return -hypot(cx, fy) * (fy >= 0 ? 1 : -1)
    }

    private static func rhombus(_ px: Float, _ py: Float, _ bx: Float, _ by: Float) -> Float {
        let x = abs(px)
        let y = abs(py)
        let dot = (bx - 2 * x) * bx - (by - 2 * y) * by
        let h = min(1, max(-1, dot / (bx * bx + by * by)))
        let d = hypot(x - 0.5 * bx * (1 - h), y - 0.5 * by * (1 + h))
        let s: Float = (x * by + y * bx - bx * by) >= 0 ? 1 : -1
        return d * s
    }

    private static func flowerField(_ x: Float, _ y: Float, _ z: Float) -> Float {
        var nearest = sqrt(x * x + y * y + z * z) - 1
        for lobe in flowerLobes {
            let dx = x - lobe.x
            let dy = y - lobe.y
            nearest = smoothMin(nearest, sqrt(dx * dx + dy * dy + z * z) - lobe.r, 0.3)
        }
        return nearest
    }

    private static func puffed(
        _ radius: Float,
        _ plate: @escaping (Float, Float) -> Float
    ) -> (Float, Float, Float) -> Float {
        { x, y, z in
            let away = max(plate(x, y), 0)
            return sqrt(away * away + z * z) - radius
        }
    }

    static func reach(_ field: (Float, Float, Float) -> Float, _ dx: Float, _ dy: Float, _ dz: Float) -> Float {
        var near: Float = 0
        var far = far
        for _ in 0..<steps {
            let middle = (near + far) * 0.5
            if field(dx * middle, dy * middle, dz * middle) < 0 {
                near = middle
            } else {
                far = middle
            }
        }
        return near
    }

    static func frontDepth(_ field: (Float, Float, Float) -> Float, _ x: Float, _ y: Float) -> Float {
        var near: Float = 0
        var far = far
        for _ in 0..<steps {
            let middle = (near + far) * 0.5
            if field(x, y, middle) < 0 {
                near = middle
            } else {
                far = middle
            }
        }
        return near
    }

    static func outward(_ field: (Float, Float, Float) -> Float, _ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
        let e: Float = 0.003
        let nx = field(x + e, y, z) - field(x - e, y, z)
        let ny = field(x, y + e, z) - field(x, y - e, z)
        let nz = (field(x, y, z + e) - field(x, y, z - e)) / depth
        let len = sqrt(nx * nx + ny * ny + nz * nz)
        let safe = len > 0 ? len : 1
        return SIMD3<Float>(nx / safe, ny / safe, nz / safe)
    }
}

@MainActor
enum BotAvatarMeshCache {
    private static var bases: [String: BodyBase] = [:]

    static func bodyBase(for familyName: String) -> BodyBase {
        if let cached = bases[familyName] { return cached }
        let built = buildBase(BotAvatarSDF.shape(named: familyName))
        bases[familyName] = built
        return built
    }

    private static func buildBase(_ shape: FamilyShape) -> BodyBase {
        let widthSegments = 48
        let heightSegments = 32
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        positions.reserveCapacity((widthSegments + 1) * (heightSegments + 1))
        normals.reserveCapacity((widthSegments + 1) * (heightSegments + 1))

        var minX: Float = .infinity
        var maxX: Float = -.infinity
        var minY: Float = .infinity
        var maxY: Float = -.infinity

        for iy in 0...heightSegments {
            let v = Float(iy) / Float(heightSegments)
            let phi = v * Float.pi
            for ix in 0...widthSegments {
                let u = Float(ix) / Float(widthSegments)
                let theta = u * Float.pi * 2

                let dx = -cos(theta) * sin(phi)
                let dy = cos(phi)
                let dz = sin(theta) * sin(phi)

                let distance = BotAvatarSDF.reach(shape.field, dx, dy, dz)
                let x = dx * distance
                let y = dy * distance
                let z = dz * distance
                let n = BotAvatarSDF.outward(shape.field, x, y, z)

                positions.append(SIMD3<Float>(x, y, z * BotAvatarSDF.depth))
                normals.append(n)

                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }

        var indices: [Int32] = []
        indices.reserveCapacity(widthSegments * heightSegments * 6)
        let stride = widthSegments + 1
        for iy in 0..<heightSegments {
            for ix in 0..<widthSegments {
                let a = Int32(iy * stride + ix)
                let b = Int32(iy * stride + ix + 1)
                let c = Int32((iy + 1) * stride + ix)
                let d = Int32((iy + 1) * stride + ix + 1)
                if iy != 0 {
                    indices.append(contentsOf: [a, d, b])
                }
                if iy != heightSegments - 1 {
                    indices.append(contentsOf: [a, c, d])
                }
            }
        }

        let eyes: [SurfaceSpot] = [-1, 1].map { side in
            let x = shape.eyeX + Float(side) * shape.eyeGap
            let y = shape.eyeY
            let d = BotAvatarSDF.frontDepth(shape.field, x, y)
            return SurfaceSpot(
                position: SIMD3<Float>(x, y, d * BotAvatarSDF.depth - 0.03),
                normal: BotAvatarSDF.outward(shape.field, x, y, d),
                scale: shape.eyeScale
            )
        }

        let mouthDepth = BotAvatarSDF.frontDepth(shape.field, shape.mouthX, shape.mouthY)
        let mouth = SurfaceSpot(
            position: SIMD3<Float>(shape.mouthX, shape.mouthY, mouthDepth * BotAvatarSDF.depth - 0.015),
            normal: BotAvatarSDF.outward(shape.field, shape.mouthX, shape.mouthY, mouthDepth),
            scale: shape.mouthScale
        )

        let chinY = max(minY + 0.25, shape.mouthY - 0.36)
        let chinDepth = BotAvatarSDF.frontDepth(shape.field, shape.mouthX, chinY)
        let chin = SurfaceSpot(
            position: SIMD3<Float>(shape.mouthX, chinY, chinDepth * BotAvatarSDF.depth),
            normal: BotAvatarSDF.outward(shape.field, shape.mouthX, chinY, chinDepth),
            scale: shape.mouthScale
        )

        let topY = BotAvatarSDF.reach(shape.field, 0, 1, 0)

        return BodyBase(
            family: shape.name,
            positions: positions,
            normals: normals,
            indices: indices,
            minX: minX,
            maxX: maxX,
            minY: minY,
            maxY: maxY,
            eyes: eyes,
            mouth: mouth,
            top: SIMD3<Float>(0, topY, 0),
            left: SIMD3<Float>(minX, shape.eyeY, 0),
            right: SIMD3<Float>(maxX, shape.eyeY, 0),
            chin: chin
        )
    }

    static func paintedGeometry(base: BodyBase, hex: String) -> SCNGeometry {
        let baseRGB = rgbFromHex(hex)
        let bodyRGB = boostSaturation(baseRGB, factor: 1.18)
        let topRGB = lerpRGB(bodyRGB, SIMD3<Float>(1, 1, 1), t: 0.04)
        let blushRGB = boostSaturation(lerpRGB(bodyRGB, SIMD3<Float>(1.0, 0.31, 0.651), t: 0.82), factor: 1.25)

        let span = max(base.maxY - base.minY, 0.001)
        var colors: [SIMD3<Float>] = []
        colors.reserveCapacity(base.positions.count)

        for pos in base.positions {
            let height = (pos.y - base.minY) / span
            let front = 0.5 + 0.5 * smoothstep(-0.2, 0.9, pos.z)
            var c = lerpRGB(topRGB, bodyRGB, t: smoothstep(0.8, 0.3, height))
            c = lerpRGB(c, blushRGB, t: smoothstep(0.42, 0.0, height) * front)
            colors.append(c)
        }

        let vertexData = base.positions.withUnsafeBytes { Data($0) }
        let normalData = base.normals.withUnsafeBytes { Data($0) }
        let colorData = colors.withUnsafeBytes { Data($0) }
        let indexData = base.indices.withUnsafeBytes { Data($0) }

        let vertexSource = SCNGeometrySource(
            data: vertexData,
            semantic: .vertex,
            vectorCount: base.positions.count,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0,
            dataStride: MemoryLayout<SIMD3<Float>>.stride
        )
        let normalSource = SCNGeometrySource(
            data: normalData,
            semantic: .normal,
            vectorCount: base.normals.count,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0,
            dataStride: MemoryLayout<SIMD3<Float>>.stride
        )
        let colorSource = SCNGeometrySource(
            data: colorData,
            semantic: .color,
            vectorCount: colors.count,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0,
            dataStride: MemoryLayout<SIMD3<Float>>.stride
        )
        let element = SCNGeometryElement(
            data: indexData,
            primitiveType: .triangles,
            primitiveCount: base.indices.count / 3,
            bytesPerIndex: MemoryLayout<Int32>.size
        )

        return SCNGeometry(sources: [vertexSource, normalSource, colorSource], elements: [element])
    }

    private static func smoothstep(_ from: Float, _ to: Float, _ x: Float) -> Float {
        let u = min(1, max(0, (x - from) / (to - from)))
        return u * u * (3 - 2 * u)
    }

    private static func lerpRGB(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t: Float) -> SIMD3<Float> {
        a + (b - a) * t
    }

    private static func rgbFromHex(_ hex: String) -> SIMD3<Float> {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return SIMD3<Float>(0, 0.7, 1)
        }
        return SIMD3<Float>(
            Float((value >> 16) & 0xFF) / 255.0,
            Float((value >> 8) & 0xFF) / 255.0,
            Float(value & 0xFF) / 255.0
        )
    }

    private static func boostSaturation(_ rgb: SIMD3<Float>, factor: Float) -> SIMD3<Float> {
        let maxC = max(rgb.x, max(rgb.y, rgb.z))
        let minC = min(rgb.x, min(rgb.y, rgb.z))
        let l = (maxC + minC) * 0.5
        let d = maxC - minC
        guard d > 0.0001 else { return rgb }
        let s = l > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC)
        var h: Float = 0
        if maxC == rgb.x {
            h = (rgb.y - rgb.z) / d + (rgb.y < rgb.z ? 6 : 0)
        } else if maxC == rgb.y {
            h = (rgb.z - rgb.x) / d + 2
        } else {
            h = (rgb.x - rgb.y) / d + 4
        }
        h /= 6
        let newS = min(1, s * factor)
        let q = l < 0.5 ? l * (1 + newS) : l + newS - l * newS
        let p = 2 * l - q
        return SIMD3<Float>(
            hueToRGB(p, q, h + 1.0 / 3.0),
            hueToRGB(p, q, h),
            hueToRGB(p, q, h - 1.0 / 3.0)
        )
    }

    private static func hueToRGB(_ p: Float, _ q: Float, _ tIn: Float) -> Float {
        var t = tIn
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1.0 / 6.0 { return p + (q - p) * 6 * t }
        if t < 0.5 { return q }
        if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6 }
        return p
    }
}
