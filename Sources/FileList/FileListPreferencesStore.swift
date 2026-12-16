import Combine
import Foundation

/// 文件列表列与排序偏好的持久化存储。
public final class FileListPreferencesStore: ObservableObject {
    public static let shared = FileListPreferencesStore()
    /// 双栏副栏专用；与 `shared` 分键持久化，互不影响。
    public static let secondary = FileListPreferencesStore(
        storageKey: FileListStorageKeys.secondaryPreferences
    )
    
    @Published public private(set) var preferences: FileListPreferences
    
    /// 列配置快捷访问，兼容重构前的 `FileListColumnStore.configuration`。
    public var configuration: FileListColumnConfiguration {
        get { preferences.columns }
        set { updateColumns(newValue) }
    }
    
    public var sort: FileListSortState {
        get { preferences.sort }
        set { updateSort(newValue) }
    }
    
    private let defaults: UserDefaults
    private let storageKey: String
    private var pendingSaveWorkItem: DispatchWorkItem?
    
    public init(
        defaults: UserDefaults = .standard,
        storageKey: String = FileListStorageKeys.preferences
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        preferences = Self.load(from: defaults, storageKey: storageKey)
        resetColumnsToDefaultIfNeeded()
    }
    
    public func save() {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        persistPreferences()
    }
    
    public func updateColumns(_ columns: FileListColumnConfiguration) {
        let normalized = FileListColumnConfiguration.normalized(columns)
        guard preferences.columns != normalized else { return }
        preferences = FileListPreferences(columns: normalized, sort: preferences.sort)
        save()
    }
    
    public func updateSort(_ sort: FileListSortState) {
        guard preferences.sort != sort else { return }
        preferences = FileListPreferences(columns: preferences.columns, sort: sort)
        // 表头连点时合并写盘，避免每次切换都同步 UserDefaults。
        scheduleDebouncedSave()
    }
    
    public func replacePreferences(_ newPreferences: FileListPreferences) {
        let normalized = FileListPreferences.normalized(newPreferences)
        guard preferences != normalized else { return }
        preferences = normalized
        save()
    }

    private func persistPreferences() {
        guard let data = preferences.encoded() else { return }
        defaults.set(data, forKey: storageKey)
    }

    private func scheduleDebouncedSave() {
        pendingSaveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingSaveWorkItem = nil
            self.persistPreferences()
        }
        pendingSaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }
    
    public func resetColumnsToDefaultIfNeeded() {
        let allSet = Set(FileListColumnID.allCases)
        if preferences.columns.order.count < FileListColumnID.allCases.count
            || !allSet.isSubset(of: Set(preferences.columns.order)) {
            updateColumns(.default)
        }
    }
    
    /// 兼容旧 API。
    public func resetToDefaultIfNeeded() {
        resetColumnsToDefaultIfNeeded()
    }
    
    // MARK: - Loading
    
    public static func load(from defaults: UserDefaults) -> FileListPreferences {
        load(from: defaults, storageKey: FileListStorageKeys.preferences)
    }

    public static func load(
        from defaults: UserDefaults,
        storageKey: String
    ) -> FileListPreferences {
        if let data = defaults.data(forKey: storageKey),
           let preferences = FileListPreferences.decode(from: data) {
            return preferences
        }

        // 副栏首次使用：从主栏偏好拷贝一份，随后各自独立演进。
        if storageKey == FileListStorageKeys.secondaryPreferences,
           let data = defaults.data(forKey: FileListStorageKeys.preferences),
           let preferences = FileListPreferences.decode(from: data) {
            return preferences
        }
        
        if storageKey == FileListStorageKeys.preferences,
           let legacyData = defaults.data(forKey: FileListStorageKeys.legacyColumns),
           let migrated = migrateLegacyColumnData(legacyData) {
            defaults.set(migrated.encoded(), forKey: storageKey)
            return migrated
        }
        
        return .default
    }
    
    /// 将旧版 `fileListColumns` 数据升级为含排序的完整偏好。
    public static func migrateLegacyColumnData(_ data: Data) -> FileListPreferences? {
        guard let columns = try? JSONDecoder().decode(FileListColumnConfiguration.self, from: data) else {
            return nil
        }
        return FileListPreferences.normalized(
            FileListPreferences(columns: columns, sort: .default)
        )
    }
}

/// 重构过渡期别名，便于现有代码逐步迁移。
public typealias FileListColumnStore = FileListPreferencesStore
