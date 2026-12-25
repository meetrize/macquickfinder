import Foundation
import GLTFKit2
import SceneKit
import simd

/// GLTFKit2 加载与 SceneKit 转换（`.glb` / `.gltf`）。
enum Model3DGLTFSupport {
    static func isGLTFExtension(_ ext: String) -> Bool {
        switch ext.lowercased() {
        case "glb", "gltf":
            return true
        default:
            return false
        }
    }

    static func loadAsset(from url: URL) throws -> GLTFAsset {
        var options: [GLTFAssetLoadingOption: Any] = [:]
        // `.gltf` 常带外部 .bin / 贴图；传入目录以便沙盒内访问关联文件。
        let directoryURL = url.deletingLastPathComponent()
        options[.assetDirectoryURLKey] = directoryURL

        return try GLTFAsset(url: url, options: options)
    }

    static func metadata(from asset: GLTFAsset, fileSize: Int64) throws -> Model3DPreviewMetadata {
        let triangleCount = countTriangles(in: asset)
        guard triangleCount > 0 else {
            throw Model3DPreviewLoader.LoaderError.emptyModel
        }
        guard triangleCount <= Model3DPreviewLoader.maxTriangleCount else {
            throw Model3DPreviewLoader.LoaderError.tooManyTriangles(triangleCount)
        }

        let size = boundingBoxSize(from: asset)
        guard size.x.isFinite, size.y.isFinite, size.z.isFinite,
              size.x > 0 || size.y > 0 || size.z > 0 else {
            throw Model3DPreviewLoader.LoaderError.unableToLoad
        }

        return Model3DPreviewMetadata(
            triangleCount: triangleCount,
            boundingBoxSize: size,
            fileSize: fileSize,
            format: .glTF
        )
    }

    static func makeModelRoot(from url: URL) throws -> SCNNode {
        let asset = try loadAsset(from: url)
        let source = GLTFSCNSceneSource(asset: asset)
        guard let scene = source.defaultScene else {
            throw Model3DPreviewLoader.LoaderError.emptyModel
        }

        let root = SCNNode()
        root.name = Model3DEnvironmentBuilder.modelRootName
        for child in scene.rootNode.childNodes {
            root.addChildNode(child)
        }
        return root
    }

    // MARK: - Metadata helpers

    private static func countTriangles(in asset: GLTFAsset) -> Int {
        var total = 0
        for mesh in asset.meshes {
            for primitive in mesh.primitives {
                total += triangleCount(in: primitive)
            }
        }
        return total
    }

    private static func triangleCount(in primitive: GLTFPrimitive) -> Int {
        switch primitive.primitiveType {
        case .triangles:
            if let indices = primitive.indices {
                return max(indices.count / 3, 0)
            }
            if let position = primitive.attribute(forName: positionAttributeName) {
                return max(position.accessor.count / 3, 0)
            }
            return 0
        case .triangleStrip:
            let vertexCount: Int
            if let indices = primitive.indices {
                vertexCount = indices.count
            } else if let position = primitive.attribute(forName: positionAttributeName) {
                vertexCount = position.accessor.count
            } else {
                return 0
            }
            return max(vertexCount - 2, 0)
        default:
            return 0
        }
    }

    /// glTF POSITION 语义名（与 `GLTFAttributeSemanticPosition` 一致）。
    private static let positionAttributeName = "POSITION"

    private static func boundingBoxSize(from asset: GLTFAsset) -> SIMD3<Float> {
        var minBounds = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var maxBounds = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var found = false

        for mesh in asset.meshes {
            for primitive in mesh.primitives {
                guard let position = primitive.attribute(forName: positionAttributeName) else {
                    continue
                }
                let accessor = position.accessor
                guard accessor.minValues.count >= 3, accessor.maxValues.count >= 3 else {
                    continue
                }
                let localMin = SIMD3<Float>(
                    accessor.minValues[0].floatValue,
                    accessor.minValues[1].floatValue,
                    accessor.minValues[2].floatValue
                )
                let localMax = SIMD3<Float>(
                    accessor.maxValues[0].floatValue,
                    accessor.maxValues[1].floatValue,
                    accessor.maxValues[2].floatValue
                )
                minBounds = simd_min(minBounds, localMin)
                maxBounds = simd_max(maxBounds, localMax)
                found = true
            }
        }

        guard found else {
            // 无 accessor min/max 时，经 SceneKit 转换再取包围盒。
            let source = GLTFSCNSceneSource(asset: asset)
            guard let scene = source.defaultScene else {
                return .zero
            }
            let bounds = scene.rootNode.boundingBox
            return SIMD3<Float>(
                Float(bounds.max.x - bounds.min.x),
                Float(bounds.max.y - bounds.min.y),
                Float(bounds.max.z - bounds.min.z)
            )
        }

        return maxBounds - minBounds
    }
}
