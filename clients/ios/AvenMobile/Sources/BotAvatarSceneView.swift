import SceneKit
import SwiftUI
import simd

struct BotAvatarSceneView: UIViewRepresentable {
    let look: AvatarLook
    let mood: BotMood
    let size: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        view.rendersContinuously = true
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = size >= 32 ? .multisampling4X : .multisampling2X
        view.autoenablesDefaultLighting = false

        let scene = SCNScene()
        setupCameraAndLights(in: scene)
        view.scene = scene
        view.delegate = context.coordinator

        context.coordinator.configure(scene: scene, look: look, mood: mood)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        uiView.antialiasingMode = size >= 32 ? .multisampling4X : .multisampling2X
        if let scene = uiView.scene {
            context.coordinator.configure(scene: scene, look: look, mood: mood)
        }
    }

    private func setupCameraAndLights(in scene: SCNScene) {
        let cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.fieldOfView = 28
        camera.zNear = 0.1
        camera.zFar = 60
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0.5, 11.6)
        cameraNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(cameraNode)

        let keyNode = SCNNode()
        let key = SCNLight()
        key.type = .directional
        key.color = UIColor(red: 1.0, green: 0.957, blue: 0.918, alpha: 1.0)
        key.intensity = 1150
        keyNode.light = key
        keyNode.position = SCNVector3(-3, 5, 7)
        keyNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(keyNode)

        let fillNode = SCNNode()
        let fill = SCNLight()
        fill.type = .directional
        fill.color = UIColor(red: 0.741, green: 0.843, blue: 1.0, alpha: 1.0)
        fill.intensity = 450
        fillNode.light = fill
        fillNode.position = SCNVector3(5, 1, 4)
        fillNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(fillNode)

        let ambientNode = SCNNode()
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = UIColor(red: 0.85, green: 0.90, blue: 0.98, alpha: 1.0)
        ambient.intensity = 520
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        private var currentLook: AvatarLook?
        private var working = false

        private var rigNode: SCNNode?
        private var tiltNode: SCNNode?
        private var eyeLids: [SCNNode] = []
        private var smileNode: SCNNode?
        private var openMouthNode: SCNNode?
        private var swayNode: SCNNode?
        private var floatNode: SCNNode?

        private var baseScale: Float = 1
        private var restY: Float = 0

        private var lastTime: TimeInterval?
        private var elapsed: Float = 0
        private var hopPhase: Float = 0
        private var hopping = false
        private var hopWeight: Float = 0
        private var workWeight: Float = 0
        private var blinkT: Float = -1
        private var nextBlinkAt: Float = 2.0
        private var seedOffset: Float = 0

        @MainActor
        func configure(scene: SCNScene, look: AvatarLook, mood: BotMood) {
            self.working = (mood == .working)
            guard currentLook != look else { return }
            currentLook = look
            seedOffset = Float(look.delayMs) / 1000.0

            rigNode?.removeFromParentNode()
            eyeLids.removeAll()
            smileNode = nil
            openMouthNode = nil
            swayNode = nil
            floatNode = nil

            let base = BotAvatarMeshCache.bodyBase(for: look.family)
            let bodyGeo = BotAvatarMeshCache.paintedGeometry(base: base, hex: look.color)
            let bodyMat = SCNMaterial()
            bodyMat.lightingModel = .physicallyBased
            bodyMat.roughness.contents = 0.52
            bodyMat.metalness.contents = 0.0
            bodyMat.clearCoat.contents = 0.35
            bodyMat.clearCoatRoughness.contents = 0.5
            bodyGeo.materials = [bodyMat]

            let width = base.maxX - base.minX
            let height = base.maxY - base.minY
            let topAccessories: Set<String> = ["beanie", "cap", "tophat", "headphones", "sprout", "halo"]
            let hasTop = topAccessories.contains(look.accessory)
            let headroom: Float = hasTop ? 0.88 : 1.0
            let scale = min(4.0 / sqrt(width * height), 4.9 / width, 4.3 / height) * headroom

            self.baseScale = scale
            self.restY = (-height * scale) * 0.5 - (hasTop ? 0.24 : 0)

            let tilt = SCNNode()
            tilt.position = SCNVector3(0, -base.minY, 0)
            tilt.addChildNode(SCNNode(geometry: bodyGeo))

            addEyes(to: tilt, base: base)
            addMouth(to: tilt, base: base)
            addAccessory(look.accessory, to: tilt, base: base)

            let rig = SCNNode()
            rig.position = SCNVector3(0, restY, 0)
            rig.scale = SCNVector3(scale, scale, scale)
            rig.addChildNode(tilt)

            scene.rootNode.addChildNode(rig)
            self.rigNode = rig
            self.tiltNode = tilt
        }

        private func addEyes(to tilt: SCNNode, base: BodyBase) {
            let whiteMat = pbrMaterial(color: .white, roughness: 0.3, clearcoat: 0.6)
            let pupilMat = pbrMaterial(color: UIColor(red: 0.016, green: 0.027, blue: 0.059, alpha: 1), roughness: 0.4, clearcoat: 0.6)
            let glintMat = SCNMaterial()
            glintMat.lightingModel = .constant
            glintMat.diffuse.contents = UIColor.white

            let sphereGeo = SCNSphere(radius: 1.0)
            sphereGeo.segmentCount = 18

            for spot in base.eyes {
                let holder = SCNNode()
                holder.simdPosition = spot.position
                holder.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: simd_normalize(spot.normal))
                holder.scale = SCNVector3(spot.scale, spot.scale, spot.scale)

                let lid = SCNNode()

                let whiteGeo = SCNSphere(radius: 1.0)
                whiteGeo.segmentCount = 18
                whiteGeo.materials = [whiteMat]
                let white = SCNNode(geometry: whiteGeo)
                white.scale = SCNVector3(0.3, 0.42, 0.17)
                lid.addChildNode(white)

                let pupilGroup = SCNNode()
                pupilGroup.position = SCNVector3(0, 0, 0.13)

                let darkGeo = SCNSphere(radius: 1.0)
                darkGeo.segmentCount = 16
                darkGeo.materials = [pupilMat]
                let dark = SCNNode(geometry: darkGeo)
                dark.scale = SCNVector3(0.17, 0.245, 0.075)

                let glintGeo = SCNSphere(radius: 1.0)
                glintGeo.segmentCount = 10
                glintGeo.materials = [glintMat]
                let glint = SCNNode(geometry: glintGeo)
                glint.scale = SCNVector3(0.042, 0.042, 0.042)
                glint.position = SCNVector3(0.055, 0.095, 0.066)

                let small = SCNNode(geometry: glintGeo)
                small.scale = SCNVector3(0.02, 0.02, 0.02)
                small.position = SCNVector3(-0.05, -0.1, 0.07)

                pupilGroup.addChildNode(dark)
                pupilGroup.addChildNode(glint)
                pupilGroup.addChildNode(small)
                lid.addChildNode(pupilGroup)

                holder.addChildNode(lid)
                tilt.addChildNode(holder)
                eyeLids.append(lid)
            }
        }

        private func addMouth(to tilt: SCNNode, base: BodyBase) {
            let spot = base.mouth
            let group = SCNNode()
            group.simdPosition = spot.position
            group.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: simd_normalize(spot.normal))
            group.scale = SCNVector3(spot.scale, spot.scale, spot.scale)

            let pupilMat = pbrMaterial(color: UIColor(red: 0.016, green: 0.027, blue: 0.059, alpha: 1), roughness: 0.4, clearcoat: 0.6)
            let tongueMat = pbrMaterial(color: UIColor(red: 1.0, green: 0.42, blue: 0.616, alpha: 1), roughness: 0.35, clearcoat: 0.5)

            let smile = buildSmileNode(material: pupilMat)
            group.addChildNode(smile)

            let open = SCNNode()
            open.position = SCNVector3(0, -0.02, 0.02)
            open.isHidden = true

            let cavityGeo = SCNSphere(radius: 1.0)
            cavityGeo.segmentCount = 16
            cavityGeo.materials = [pupilMat]
            let cavity = SCNNode(geometry: cavityGeo)
            cavity.scale = SCNVector3(0.18, 0.16, 0.075)

            let tongueGeo = SCNSphere(radius: 1.0)
            tongueGeo.segmentCount = 14
            tongueGeo.materials = [tongueMat]
            let tongue = SCNNode(geometry: tongueGeo)
            tongue.scale = SCNVector3(0.11, 0.075, 0.055)
            tongue.position = SCNVector3(0, -0.07, 0.04)

            open.addChildNode(cavity)
            open.addChildNode(tongue)
            group.addChildNode(open)

            tilt.addChildNode(group)
            self.smileNode = smile
            self.openMouthNode = open
        }

        private func buildSmileNode(material: SCNMaterial) -> SCNNode {
            let holder = SCNNode()
            let segments = 12
            let p0 = SIMD3<Float>(-0.22, 0.04, 0.01)
            let p1 = SIMD3<Float>(0.0, -0.10, 0.03)
            let p2 = SIMD3<Float>(0.22, 0.04, 0.01)

            func bezier(_ t: Float) -> SIMD3<Float> {
                let mt = 1 - t
                return mt * mt * p0 + 2 * mt * t * p1 + t * t * p2
            }

            for i in 0..<segments {
                let a = bezier(Float(i) / Float(segments))
                let b = bezier(Float(i + 1) / Float(segments))
                let diff = b - a
                let len = simd_length(diff)
                let cap = SCNCapsule(capRadius: 0.036, height: CGFloat(len + 0.072))
                cap.materials = [material]
                let node = SCNNode(geometry: cap)
                node.simdPosition = (a + b) * 0.5
                node.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(diff))
                holder.addChildNode(node)
            }
            return holder
        }

        private func addAccessory(_ kind: String, to tilt: SCNNode, base: BodyBase) {
            switch kind {
            case "beanie":
                let root = SCNNode()
                root.position = SCNVector3(base.top.x, base.top.y - 0.18, -0.04)
                root.eulerAngles = SCNVector3(-0.14, 0, 0)
                let knit = pbrMaterial(hex: "#e84a5f", roughness: 0.72, clearcoat: 0.1)
                let trim = pbrMaterial(hex: "#ff7582", roughness: 0.68, clearcoat: 0.12)

                let domeGeo = SCNSphere(radius: 0.72)
                domeGeo.materials = [knit]
                let dome = SCNNode(geometry: domeGeo)
                dome.scale = SCNVector3(1.06, 0.82, 0.95)

                let brimGeo = SCNTorus(ringRadius: 0.72, pipeRadius: 0.14)
                brimGeo.materials = [trim]
                let brim = SCNNode(geometry: brimGeo)
                brim.scale = SCNVector3(1.04, 1.0, 0.94)

                let pomGeo = SCNSphere(radius: 0.22)
                pomGeo.materials = [trim]
                let pom = SCNNode(geometry: pomGeo)
                pom.position = SCNVector3(0, 0.64, -0.04)

                root.addChildNode(dome)
                root.addChildNode(brim)
                root.addChildNode(pom)
                tilt.addChildNode(root)

            case "cap":
                let root = SCNNode()
                root.position = SCNVector3(base.top.x, base.top.y - 0.16, 0.04)
                root.eulerAngles = SCNVector3(-0.1, 0, 0)
                let cloth = pbrMaterial(hex: "#2563eb", roughness: 0.58, clearcoat: 0.15)
                let visorMat = pbrMaterial(hex: "#1d4ed8", roughness: 0.45, clearcoat: 0.25)

                let domeGeo = SCNSphere(radius: 0.74)
                domeGeo.materials = [cloth]
                let dome = SCNNode(geometry: domeGeo)
                dome.scale = SCNVector3(1.04, 0.72, 0.96)

                let btnGeo = SCNSphere(radius: 0.09)
                btnGeo.materials = [visorMat]
                let btn = SCNNode(geometry: btnGeo)
                btn.position = SCNVector3(0, 0.54, 0)

                let visorGeo = SCNCylinder(radius: 0.68, height: 0.09)
                visorGeo.materials = [visorMat]
                let visor = SCNNode(geometry: visorGeo)
                visor.position = SCNVector3(0, 0.02, 0.46)
                visor.eulerAngles = SCNVector3(0.16, 0, 0)
                visor.scale = SCNVector3(1.02, 1, 0.85)

                root.addChildNode(dome)
                root.addChildNode(btn)
                root.addChildNode(visor)
                tilt.addChildNode(root)

            case "tophat":
                let root = SCNNode()
                root.position = SCNVector3(base.top.x + 0.08, base.top.y - 0.06, 0.02)
                root.eulerAngles = SCNVector3(-0.08, 0, -0.12)
                let felt = pbrMaterial(hex: "#1f2430", roughness: 0.62, clearcoat: 0.18)
                let ribbon = pbrMaterial(hex: "#f59e0b", roughness: 0.32, metalness: 0.25, clearcoat: 0.4)

                let brimGeo = SCNCylinder(radius: 0.87, height: 0.08)
                brimGeo.materials = [felt]
                let brim = SCNNode(geometry: brimGeo)
                brim.scale = SCNVector3(1, 1, 0.92)

                let crownGeo = SCNCylinder(radius: 0.53, height: 0.78)
                crownGeo.materials = [felt]
                let crown = SCNNode(geometry: crownGeo)
                crown.position = SCNVector3(0, 0.42, 0)

                let bandGeo = SCNCylinder(radius: 0.54, height: 0.16)
                bandGeo.materials = [ribbon]
                let band = SCNNode(geometry: bandGeo)
                band.position = SCNVector3(0, 0.13, 0)

                root.addChildNode(brim)
                root.addChildNode(crown)
                root.addChildNode(band)
                tilt.addChildNode(root)

            case "glasses", "shades":
                guard base.eyes.count == 2 else { return }
                let shades = (kind == "shades")
                let root = SCNNode()
                let frameMat = pbrMaterial(
                    hex: shades ? "#141820" : "#272d3a",
                    roughness: shades ? 0.22 : 0.28,
                    metalness: shades ? 0.2 : 0.55,
                    clearcoat: 0.65
                )
                let lensMat = shades
                    ? pbrMaterial(hex: "#0f172a", roughness: 0.12, metalness: 0.35, clearcoat: 0.95)
                    : nil

                let leftEye = base.eyes[0]
                let rightEye = base.eyes[1]
                let radius = CGFloat(0.42 * leftEye.scale)
                let tube = CGFloat(shades ? 0.06 : 0.045)

                for eye in [leftEye, rightEye] {
                    let holder = SCNNode()
                    holder.simdPosition = SIMD3<Float>(eye.position.x, eye.position.y, eye.position.z + 0.22 * eye.scale)
                    holder.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: simd_normalize(eye.normal))

                    let ringGeo = SCNTorus(ringRadius: radius, pipeRadius: tube)
                    ringGeo.materials = [frameMat]
                    let ring = SCNNode(geometry: ringGeo)
                    ring.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
                    holder.addChildNode(ring)

                    if let lensMat {
                        let lensGeo = SCNCylinder(radius: radius * 0.94, height: 0.04)
                        lensGeo.materials = [lensMat]
                        let lens = SCNNode(geometry: lensGeo)
                        lens.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
                        holder.addChildNode(lens)
                    }
                    root.addChildNode(holder)
                }

                let gap = max(0.08, rightEye.position.x - leftEye.position.x - Float(radius) * 1.85)
                let bridgeGeo = SCNCylinder(radius: tube * 0.72, height: CGFloat(gap))
                bridgeGeo.materials = [frameMat]
                let bridge = SCNNode(geometry: bridgeGeo)
                bridge.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
                bridge.position = SCNVector3(
                    (leftEye.position.x + rightEye.position.x) * 0.5,
                    (leftEye.position.y + rightEye.position.y) * 0.5 + 0.04,
                    max(leftEye.position.z, rightEye.position.z) + 0.22 * leftEye.scale
                )
                root.addChildNode(bridge)
                tilt.addChildNode(root)

            case "headphones":
                let root = SCNNode()
                let bandMat = pbrMaterial(hex: "#272d3a", roughness: 0.35, metalness: 0.3, clearcoat: 0.5)
                let cupMat = pbrMaterial(hex: "#38bdf8", roughness: 0.28, metalness: 0.15, clearcoat: 0.6)
                let padMat = pbrMaterial(hex: "#111622", roughness: 0.75, clearcoat: 0.08)

                let halfSpan = (base.right.x - base.left.x) * 0.5 + 0.12
                let centerX = (base.left.x + base.right.x) * 0.5
                let earY = base.left.y
                let archHeight = max(0.8, base.top.y - earY + 0.24)

                let bandGeo = SCNTorus(ringRadius: 1.0, pipeRadius: 0.095)
                bandGeo.materials = [bandMat]
                let band = SCNNode(geometry: bandGeo)
                band.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
                band.position = SCNVector3(centerX, earY, 0)
                band.scale = SCNVector3(halfSpan, 1, archHeight)
                root.addChildNode(band)

                for side in [-1.0 as Float, 1.0 as Float] {
                    let cupGroup = SCNNode()
                    cupGroup.position = SCNVector3(centerX + side * (halfSpan + 0.02), earY, 0.04)

                    let cupGeo = SCNCylinder(radius: 0.34, height: 0.24)
                    cupGeo.materials = [cupMat]
                    let cup = SCNNode(geometry: cupGeo)
                    cup.eulerAngles = SCNVector3(0, 0, side * Float.pi / 2)

                    let padGeo = SCNTorus(ringRadius: 0.3, pipeRadius: 0.09)
                    padGeo.materials = [padMat]
                    let pad = SCNNode(geometry: padGeo)
                    pad.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
                    pad.position = SCNVector3(-side * 0.11, 0, 0)

                    cupGroup.addChildNode(cup)
                    cupGroup.addChildNode(pad)
                    root.addChildNode(cupGroup)
                }
                tilt.addChildNode(root)

            case "sprout":
                let root = SCNNode()
                root.position = SCNVector3(base.top.x, base.top.y - 0.08, 0)
                let sway = SCNNode()
                let stemMat = pbrMaterial(hex: "#16a34a", roughness: 0.45, clearcoat: 0.3)
                let leafMat = pbrMaterial(hex: "#4ade80", roughness: 0.35, clearcoat: 0.45)

                let stemGeo = SCNCapsule(capRadius: 0.06, height: 0.68)
                stemGeo.materials = [stemMat]
                let stem = SCNNode(geometry: stemGeo)
                stem.position = SCNVector3(0.02, 0.32, 0)
                stem.eulerAngles = SCNVector3(0, 0, -0.08)

                let leafGeo = SCNSphere(radius: 0.28)
                leafGeo.materials = [leafMat]
                let leftLeaf = SCNNode(geometry: leafGeo)
                leftLeaf.scale = SCNVector3(1.25, 0.48, 0.72)
                leftLeaf.position = SCNVector3(-0.28, 0.66, 0.02)
                leftLeaf.eulerAngles = SCNVector3(0, 0, 0.42)

                let rightLeaf = SCNNode(geometry: leafGeo)
                rightLeaf.scale = SCNVector3(1.15, 0.44, 0.68)
                rightLeaf.position = SCNVector3(0.26, 0.62, -0.02)
                rightLeaf.eulerAngles = SCNVector3(0, 0, -0.5)

                sway.addChildNode(stem)
                sway.addChildNode(leftLeaf)
                sway.addChildNode(rightLeaf)
                root.addChildNode(sway)
                tilt.addChildNode(root)
                self.swayNode = sway

            case "halo":
                let root = SCNNode()
                root.position = SCNVector3(base.top.x, base.top.y + 0.36, 0)
                let floatNode = SCNNode()
                let gold = pbrMaterial(
                    hex: "#fde047",
                    roughness: 0.18,
                    metalness: 0.55,
                    clearcoat: 0.8,
                    emissiveHex: "#facc15"
                )
                let ringGeo = SCNTorus(ringRadius: 0.68, pipeRadius: 0.085)
                ringGeo.materials = [gold]
                let ring = SCNNode(geometry: ringGeo)
                ring.eulerAngles = SCNVector3(-0.18, 0, 0)
                floatNode.addChildNode(ring)
                root.addChildNode(floatNode)
                tilt.addChildNode(root)
                self.floatNode = floatNode

            case "bowtie":
                let root = SCNNode()
                root.simdPosition = SIMD3<Float>(base.chin.position.x, base.chin.position.y, base.chin.position.z + 0.08)
                root.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: simd_normalize(base.chin.normal))
                root.scale = SCNVector3(base.chin.scale, base.chin.scale, base.chin.scale)

                let silk = pbrMaterial(hex: "#e11d48", roughness: 0.38, clearcoat: 0.35)
                let knotMat = pbrMaterial(hex: "#be123c", roughness: 0.35, clearcoat: 0.4)

                let wingGeo = SCNCone(topRadius: 0, bottomRadius: 0.22, height: 0.42)
                wingGeo.materials = [silk]
                let leftWing = SCNNode(geometry: wingGeo)
                leftWing.eulerAngles = SCNVector3(0, 0, -Float.pi / 2)
                leftWing.scale = SCNVector3(1, 1, 0.45)
                leftWing.position = SCNVector3(-0.22, 0, 0)

                let rightWing = SCNNode(geometry: wingGeo)
                rightWing.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
                rightWing.scale = SCNVector3(1, 1, 0.45)
                rightWing.position = SCNVector3(0.22, 0, 0)

                let knotGeo = SCNSphere(radius: 0.11)
                knotGeo.materials = [knotMat]
                let knot = SCNNode(geometry: knotGeo)
                knot.scale = SCNVector3(0.95, 1.05, 0.7)

                root.addChildNode(leftWing)
                root.addChildNode(rightWing)
                root.addChildNode(knot)
                tilt.addChildNode(root)

            default:
                break
            }
        }

        private func pbrMaterial(
            color: UIColor,
            roughness: CGFloat = 0.42,
            metalness: CGFloat = 0.05,
            clearcoat: CGFloat = 0.35,
            emissive: UIColor? = nil
        ) -> SCNMaterial {
            let mat = SCNMaterial()
            mat.lightingModel = .physicallyBased
            mat.diffuse.contents = color
            mat.roughness.contents = roughness
            mat.metalness.contents = metalness
            mat.clearCoat.contents = clearcoat
            mat.clearCoatRoughness.contents = 0.35
            if let emissive {
                mat.emission.contents = emissive
                mat.emission.intensity = 0.45
            }
            return mat
        }

        private func pbrMaterial(
            hex: String,
            roughness: CGFloat = 0.42,
            metalness: CGFloat = 0.05,
            clearcoat: CGFloat = 0.35,
            emissiveHex: String? = nil
        ) -> SCNMaterial {
            pbrMaterial(
                color: uiColor(hex: hex),
                roughness: roughness,
                metalness: metalness,
                clearcoat: clearcoat,
                emissive: emissiveHex.map { uiColor(hex: $0) }
            )
        }

        private func uiColor(hex: String) -> UIColor {
            let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
                return .white
            }
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255.0,
                green: CGFloat((value >> 8) & 0xFF) / 255.0,
                blue: CGFloat(value & 0xFF) / 255.0,
                alpha: 1.0
            )
        }

        func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
            let dt: Float
            if let last = lastTime {
                dt = min(0.05, max(0.001, Float(time - last)))
            } else {
                dt = 1.0 / 60.0
            }
            lastTime = time
            elapsed += dt

            if working && !hopping {
                hopping = true
                hopPhase = 0
            }
            if hopping {
                hopPhase += dt / 1.05
                if hopPhase >= 1.0 {
                    hopPhase -= 1.0
                    if !working {
                        hopPhase = 0
                        hopping = false
                    }
                }
            }

            let targetWork: Float = working ? 1 : 0
            workWeight += (targetWork - workWeight) * (1 - exp(-6 * dt))
            let targetHop: Float = hopping ? 1 : 0
            hopWeight += (targetHop - hopWeight) * (1 - exp(-10 * dt))

            // Blink logic
            if elapsed > nextBlinkAt && blinkT < 0 {
                blinkT = 0
            }
            var blinkScale: Float = 1.0
            if blinkT >= 0 {
                blinkT += dt
                let u = blinkT / 0.16
                if u >= 1 {
                    blinkT = -1
                    nextBlinkAt = elapsed + 2.0 + Float.random(in: 0...3.2)
                } else {
                    blinkScale = u < 0.5 ? (1 - u * 2 * 0.96) : (0.04 + (u - 0.5) * 2 * 0.96)
                }
            }

            let t = elapsed + seedOffset
            let idleLift = (sin(t * 1.8) * 0.5 + 0.5) * 0.08 * (1 - workWeight)
            let hopLift = sin(hopPhase * Float.pi * 2) * 0.28 * hopWeight
            let lift = idleLift + max(0, hopLift)

            let sx = 1 + sin(t * 2.1) * 0.02 * (1 - workWeight) - sin(hopPhase * Float.pi * 2) * 0.05 * hopWeight
            let sy = 1 - sin(t * 2.1) * 0.02 * (1 - workWeight) + sin(hopPhase * Float.pi * 2) * 0.08 * hopWeight
            let rotZ = sin(t * 1.3) * 0.06 * (1 - workWeight) + sin(hopPhase * Float.pi * 2) * 0.12 * hopWeight
            let rotY = sin(t * 0.8) * 0.08 * (1 - workWeight)

            rigNode?.position = SCNVector3(0, restY + lift * 0.45, 0)
            rigNode?.scale = SCNVector3(baseScale * sx, baseScale * sy, baseScale)
            tiltNode?.eulerAngles = SCNVector3(0, rotY, rotZ)

            for lid in eyeLids {
                lid.scale = SCNVector3(1, max(0.04, blinkScale * 0.92), 1)
            }

            let mouthOpen = workWeight * (0.35 + 0.25 * (sin(t * 6.0) * 0.5 + 0.5))
            smileNode?.isHidden = mouthOpen >= 0.45
            openMouthNode?.isHidden = mouthOpen <= 0.08
            openMouthNode?.scale = SCNVector3(0.65 + mouthOpen * 0.45, max(0.05, mouthOpen), 1)

            swayNode?.eulerAngles = SCNVector3(0, 0, sin(t * 2.2) * 0.12 + rotZ * 0.5)
            floatNode?.position = SCNVector3(0, sin(t * 2.4) * 0.06, 0)
        }
    }
}
