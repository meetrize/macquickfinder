import Foundation

/// 将顶层拖放/粘贴项展开为可逐步汇报进度的传输步骤。
/// - 同卷 move：整项 `moveItem`（rename，通常瞬间完成）
/// - copy / 跨卷 move：目录按文件展开，避免整树一次 `copyItem` 导致进度条卡在 0%
enum FileTransferWorkPlan {
    enum Step {
        /// 整项传输（同卷 move 用 rename；无法展开目录时退回整树 copy）。
        case atomicTransfer(source: URL, destination: URL, weight: Int64, displayName: String, move: Bool)
        case createDirectory(URL)
        case copyFile(source: URL, destination: URL, weight: Int64, displayName: String)
        /// 跨卷 move：文件树复制成功后删除源。
        case removeSource(URL)

        var progressWeight: Int64 {
            switch self {
            case .atomicTransfer(_, _, let weight, _, _), .copyFile(_, _, let weight, _):
                return max(weight, 1)
            case .createDirectory, .removeSource:
                return 0
            }
        }

        var reportsProgress: Bool { progressWeight > 0 }

        var displayName: String? {
            switch self {
            case .atomicTransfer(_, _, _, let name, _), .copyFile(_, _, _, let name):
                return name
            case .createDirectory(let url):
                return url.lastPathComponent
            case .removeSource(let url):
                return url.lastPathComponent
            }
        }
    }

    struct Plan {
        let recordedPairs: [RecordedFilePair]
        let steps: [Step]

        var progressReportingStepCount: Int {
            steps.reduce(0) { $0 + ($1.reportsProgress ? 1 : 0) }
        }

        var weightPlan: FileTransferCenter.WeightPlan {
            let weights = steps.compactMap { step -> Int64? in
                let weight = step.progressWeight
                return weight > 0 ? weight : nil
            }
            let total = max(weights.reduce(0, +), 1)
            return FileTransferCenter.WeightPlan(
                weights: weights.isEmpty ? [1] : weights,
                totalWeight: weights.isEmpty ? 1 : total
            )
        }
    }

    /// 纯 I/O，可在后台线程调用。
    nonisolated static func make(
        urls: [URL],
        copy: Bool,
        destinationDirectory: URL
    ) -> Plan {
        let fileManager = FileManager.default
        var recordedPairs: [RecordedFilePair] = []
        var steps: [Step] = []

        for sourceURL in urls {
            let destinationURL = uniqueDestinationURL(
                for: sourceURL.lastPathComponent,
                in: destinationDirectory,
                fileManager: fileManager
            )
            recordedPairs.append(RecordedFilePair(source: sourceURL, destination: destinationURL))

            let isDirectory = (try? sourceURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let sameVolume = FileTransferVolume.isLikelySameVolume(
                sources: [sourceURL],
                destination: destinationDirectory
            )

            if !copy && sameVolume {
                steps.append(
                    .atomicTransfer(
                        source: sourceURL,
                        destination: destinationURL,
                        weight: estimateWeight(for: sourceURL, fileManager: fileManager),
                        displayName: sourceURL.lastPathComponent,
                        move: true
                    )
                )
                continue
            }

            if !isDirectory {
                steps.append(
                    .copyFile(
                        source: sourceURL,
                        destination: destinationURL,
                        weight: estimateFileWeight(for: sourceURL),
                        displayName: sourceURL.lastPathComponent
                    )
                )
                if !copy {
                    steps.append(.removeSource(sourceURL))
                }
                continue
            }

            appendDirectoryCopySteps(
                sourceRoot: sourceURL,
                destinationRoot: destinationURL,
                fileManager: fileManager,
                into: &steps
            )
            if !copy {
                steps.append(.removeSource(sourceURL))
            }
        }

        if steps.isEmpty {
            steps = urls.map {
                Step.atomicTransfer(
                    source: $0,
                    destination: $0,
                    weight: 1,
                    displayName: $0.lastPathComponent,
                    move: !copy
                )
            }
        }

        return Plan(recordedPairs: recordedPairs, steps: steps)
    }

    private nonisolated static func appendDirectoryCopySteps(
        sourceRoot: URL,
        destinationRoot: URL,
        fileManager: FileManager,
        into steps: inout [Step]
    ) {
        guard let enumerator = fileManager.enumerator(
            at: sourceRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey],
            options: []
        ) else {
            // 无法枚举时退回整树 copy，至少能完成传输。
            steps.append(
                .atomicTransfer(
                    source: sourceRoot,
                    destination: destinationRoot,
                    weight: estimateWeight(for: sourceRoot, fileManager: fileManager),
                    displayName: sourceRoot.lastPathComponent,
                    move: false
                )
            )
            return
        }

        steps.append(.createDirectory(destinationRoot))

        let sourcePath = (sourceRoot.standardizedFileURL.path as NSString).standardizingPath
        while let item = enumerator.nextObject() as? URL {
            let values = try? item.resourceValues(forKeys: [
                .isDirectoryKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ])
            let itemPath = (item.standardizedFileURL.path as NSString).standardizingPath
            guard itemPath.hasPrefix(sourcePath) else { continue }
            let relativePath = String(itemPath.dropFirst(sourcePath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !relativePath.isEmpty else { continue }

            let destinationURL = destinationRoot.appendingPathComponent(relativePath)

            if values?.isDirectory == true, values?.isSymbolicLink != true {
                steps.append(.createDirectory(destinationURL))
                continue
            }

            steps.append(
                .copyFile(
                    source: item,
                    destination: destinationURL,
                    weight: estimateFileWeight(for: item, resourceValues: values),
                    displayName: item.lastPathComponent
                )
            )
        }
    }

    private nonisolated static func estimateWeight(for url: URL, fileManager: FileManager) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if values?.isDirectory == true {
            // 浅层估算：直接子项大小之和，避免全树预扫描拖慢开场。
            guard let children = try? fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: []
            ) else {
                return 1
            }
            let sum = children.reduce(Int64(0)) { partial, child in
                let childValues = try? child.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if childValues?.isDirectory == true {
                    return partial + 1
                }
                return partial + max(Int64(childValues?.fileSize ?? 0), 1)
            }
            return max(sum, 1)
        }
        return max(Int64(values?.fileSize ?? 0), 1)
    }

    private nonisolated static func estimateFileWeight(
        for url: URL,
        resourceValues: URLResourceValues? = nil
    ) -> Int64 {
        let values = resourceValues ?? (try? url.resourceValues(forKeys: [.fileSizeKey]))
        return max(Int64(values?.fileSize ?? 0), 1)
    }

    private nonisolated static func uniqueDestinationURL(
        for name: String,
        in directory: URL,
        fileManager: FileManager
    ) -> URL {
        var candidate = directory.appendingPathComponent(name)
        if !fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }

        let baseName = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        var counter = 1
        while fileManager.fileExists(atPath: candidate.path) {
            let newName: String
            if pathExtension.isEmpty {
                newName = "\(baseName) \(counter)"
            } else {
                newName = "\(baseName) \(counter).\(pathExtension)"
            }
            candidate = directory.appendingPathComponent(newName)
            counter += 1
        }
        return candidate
    }
}
