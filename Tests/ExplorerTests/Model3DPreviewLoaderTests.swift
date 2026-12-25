import XCTest
@testable import Explorer

final class Model3DPreviewLoaderTests: XCTestCase {
    private let sampleSTL = """
    solid test
      facet normal 0 0 1
        outer loop
          vertex 0 0 0
          vertex 1 0 0
          vertex 0 1 0
        endloop
      endfacet
    endsolid test
    """

    func testLoadParsesTriangleMetadata() throws {
        let url = try writeTemporarySTL(sampleSTL)
        defer { try? FileManager.default.removeItem(at: url) }

        let content = try Model3DPreviewLoader.load(from: url)
        XCTAssertEqual(content.metadata.triangleCount, 1)
        XCTAssertGreaterThan(content.metadata.boundingBoxSize.x, 0)
        XCTAssertGreaterThan(content.metadata.boundingBoxSize.y, 0)
        XCTAssertEqual(content.sourcePath, url.path)
    }

    func testLoadRejectsEmptyFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("empty-\(UUID().uuidString).stl")
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try Model3DPreviewLoader.load(from: url)) { error in
            XCTAssertTrue(error is Model3DPreviewLoader.LoaderError)
        }
    }

    func testL10nModel3DKeysAreTranslated() {
        XCTAssertNotEqual(L10n.Preview.Model3D.unitHintSTL, "preview.model3d.unit_hint")
        XCTAssertNotEqual(L10n.Preview.Model3D.unitHintGLTF, "preview.model3d.unit_hint_gltf")
        XCTAssertNotEqual(L10n.Preview.Model3D.triangles(12), "preview.model3d.triangles %lld")
        XCTAssertNotEqual(
            L10n.Preview.Model3D.dimensions(1.0, 2.0, 3.0),
            "preview.model3d.dimensions %.1f %.1f %.1f"
        )
        XCTAssertNotEqual(L10n.Preview.Toolbar.copyModelInfo, "preview.toolbar.copy_model_info")
        XCTAssertNotEqual(L10n.Preview.Toolbar.model3dWireframe, "preview.toolbar.model3d_wireframe")
        XCTAssertNotEqual(L10n.Preview.Toolbar.model3dSolid, "preview.toolbar.model3d_solid")
        XCTAssertNotEqual(L10n.Preview.Toolbar.model3dRotateUp, "preview.toolbar.model3d_rotate_up")
        XCTAssertNotEqual(L10n.Preview.Toolbar.model3dRotateDown, "preview.toolbar.model3d_rotate_down")
        XCTAssertNotEqual(L10n.Error.Model3D.unableToLoad, "error.model3d.unable_to_load")
        XCTAssertNotEqual(L10n.Error.Model3D.emptyModel, "error.model3d.empty_model")
        XCTAssertNotEqual(L10n.Error.Model3D.fileTooLarge, "error.model3d.file_too_large")
        XCTAssertNotEqual(L10n.Error.Model3D.tooManyTriangles(100), "error.model3d.too_many_triangles %lld")
    }

    func testLoadGLBParsesTriangleMetadata() throws {
        let url = try writeTemporaryGLB()
        defer { try? FileManager.default.removeItem(at: url) }

        let content = try Model3DPreviewLoader.load(from: url)
        XCTAssertEqual(content.metadata.format, .glTF)
        XCTAssertEqual(content.metadata.triangleCount, 1)
        XCTAssertGreaterThan(content.metadata.boundingBoxSize.x, 0)
        XCTAssertGreaterThan(content.metadata.boundingBoxSize.y, 0)
        XCTAssertEqual(content.metadata.unitHint, L10n.Preview.Model3D.unitHintGLTF)
    }

    func testStudioScenePreservesGLTFMaterialsInSolidMode() throws {
        let url = try writeTemporaryGLB()
        defer { try? FileManager.default.removeItem(at: url) }

        let content = try Model3DPreviewLoader.load(from: url)
        let scene = Model3DEnvironmentBuilder.makeStudioScene(
            from: url,
            boundingSize: content.metadata.boundingBoxSize,
            wireframe: false,
            preserveSourceMaterials: true
        )
        XCTAssertNotNil(Model3DEnvironmentBuilder.modelRoot(in: scene))
    }

    func testSummaryTextIncludesMetadata() throws {
        let url = try writeTemporarySTL(sampleSTL)
        defer { try? FileManager.default.removeItem(at: url) }

        let content = try Model3DPreviewLoader.load(from: url)
        XCTAssertTrue(content.summaryText.contains("1"))
        XCTAssertFalse(content.summaryText.isEmpty)
    }

    func testStudioSceneIncludesEnvironmentNodes() throws {
        let url = try writeTemporarySTL(sampleSTL)
        defer { try? FileManager.default.removeItem(at: url) }

        let content = try Model3DPreviewLoader.load(from: url)
        let scene = Model3DEnvironmentBuilder.makeStudioScene(
            from: url,
            boundingSize: content.metadata.boundingBoxSize,
            wireframe: false
        )

        XCTAssertNotNil(Model3DEnvironmentBuilder.modelRoot(in: scene))
        XCTAssertNotNil(scene.rootNode.childNode(withName: Model3DEnvironmentBuilder.groundGridName, recursively: false))
        XCTAssertNotNil(scene.rootNode.childNode(withName: Model3DEnvironmentBuilder.keyLightName, recursively: false))
        XCTAssertNotNil(scene.rootNode.childNode(withName: Model3DEnvironmentBuilder.ambientLightName, recursively: false))
        XCTAssertNotNil(scene.background.contents)
    }

    func testStudioSceneHidesGroundGridInWireframeMode() throws {
        let url = try writeTemporarySTL(sampleSTL)
        defer { try? FileManager.default.removeItem(at: url) }

        let content = try Model3DPreviewLoader.load(from: url)
        let scene = Model3DEnvironmentBuilder.makeStudioScene(
            from: url,
            boundingSize: content.metadata.boundingBoxSize,
            wireframe: true
        )

        let grid = scene.rootNode.childNode(withName: Model3DEnvironmentBuilder.groundGridName, recursively: false)
        XCTAssertEqual(grid?.isHidden, true)
    }

    private func writeTemporarySTL(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-\(UUID().uuidString).stl")
        try contents.data(using: .utf8)?.write(to: url)
        return url
    }

    /// 最小合法单三角形 GLB（glTF 2.0 binary）。
    private func writeTemporaryGLB() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-\(UUID().uuidString).glb")
        try Self.makeMinimalTriangleGLB().write(to: url)
        return url
    }

    private static func makeMinimalTriangleGLB() -> Data {
        var bin = Data()
        for value: Float in [0, 0, 0, 1, 0, 0, 0, 1, 0] {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { bin.append(contentsOf: $0) }
        }
        for value: UInt16 in [0, 1, 2] {
            var bits = value.littleEndian
            withUnsafeBytes(of: &bits) { bin.append(contentsOf: $0) }
        }
        let binPad = (4 - (bin.count % 4)) % 4
        bin.append(Data(repeating: 0, count: binPad))

        let jsonObject: [String: Any] = [
            "asset": ["version": "2.0"],
            "buffers": [["byteLength": bin.count]],
            "bufferViews": [
                ["buffer": 0, "byteOffset": 0, "byteLength": 36, "target": 34962],
                ["buffer": 0, "byteOffset": 36, "byteLength": 6, "target": 34963],
            ],
            "accessors": [
                [
                    "bufferView": 0,
                    "componentType": 5126,
                    "count": 3,
                    "type": "VEC3",
                    "max": [1, 1, 0],
                    "min": [0, 0, 0],
                ],
                [
                    "bufferView": 1,
                    "componentType": 5123,
                    "count": 3,
                    "type": "SCALAR",
                ],
            ],
            "meshes": [[
                "primitives": [[
                    "attributes": ["POSITION": 0],
                    "indices": 1,
                ]],
            ]],
            "nodes": [["mesh": 0]],
            "scenes": [["nodes": [0]]],
            "scene": 0,
        ]
        var jsonBytes = try! JSONSerialization.data(withJSONObject: jsonObject, options: [])
        let jsonPad = (4 - (jsonBytes.count % 4)) % 4
        jsonBytes.append(Data(repeating: 0x20, count: jsonPad))

        var glb = Data()
        func appendUInt32(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { glb.append(contentsOf: $0) }
        }
        appendUInt32(0x46546C67) // glTF
        appendUInt32(2)
        appendUInt32(0) // total length placeholder
        appendUInt32(UInt32(jsonBytes.count))
        appendUInt32(0x4E4F534A) // JSON
        glb.append(jsonBytes)
        appendUInt32(UInt32(bin.count))
        appendUInt32(0x004E4942) // BIN\0
        glb.append(bin)

        var total = UInt32(glb.count).littleEndian
        withUnsafeBytes(of: &total) { glb.replaceSubrange(8..<12, with: $0) }
        return glb
    }
}
