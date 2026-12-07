import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/album.dart';
import 'album_date_backfill.dart';
import 'library_snapshots.dart';
import 'library_store.dart';
import 'person_name_backfill.dart';

final libraryStoreProvider = Provider<LibraryStore>((ref) => LibraryStore());

/// 库历史快照（1.99.62）：落盘前留一份上一版，误删/误覆盖可回滚
final librarySnapshotsProvider = Provider<LibrarySnapshots>((ref) {
  return LibrarySnapshots(store: ref.watch(libraryStoreProvider));
});

/// 音声库状态：加载 / 合并导入 / 单张更新（收藏、刮削）/ 删除 / 落盘
class LibraryNotifier extends StateNotifier<List<Album>> {
  LibraryNotifier(this._store, [this._snapshots]) : super([]);

  final LibraryStore _store;
  final LibrarySnapshots? _snapshots;

  /// 留一份快照。`force: false` 走节流（进度类高频写不重复留档）。
  /// 快照失败绝不影响库操作本身，所以这里吞掉异常只打日志。
  Future<void> _snapshot(String reason, {bool force = true}) async {
    final snapshots = _snapshots;
    if (snapshots == null) return;
    try {
      await snapshots.capture(reason: reason, force: force);
    } catch (e) {
      debugPrint('[Snapshot] capture failed ($reason): $e');
    }
  }

  Future<void> load() async {
    final raw = await _store.load();
    // 两个幂等迁移串联：先补添加时间（1.99.69），再清洗人名换行重复（1.99.72）。
    // 任一产生变更才写盘（identical 是「无事可做」信号），绝不每次启动都重写库文件。
    final dated = backfillMissingDates(raw);
    final albums = normalizeAlbumPersonNames(dated);
    state = albums;
    if (identical(albums, raw)) return;
    final reason = identical(dated, raw)
        ? 'migrate-person-names'
        : 'migrate-date';
    await _snapshot(reason, force: false);
    try {
      await _store.save(albums);
    } catch (e) {
      // 磁盘不可写/已满：不阻塞启动，下次启动会再试
      debugPrint('[Migrate] backfill save failed ($reason): $e');
    }
  }

  /// 整体替换（清理失效记录后使用）
  Future<void> replaceAll(List<Album> albums) async {
    await _snapshot('replace');
    // 备份恢复同样要补：老备份里可能没有 date（否则整库沉到 1970），
    // 也可能带着换行重复的人名（否则卡片又渲染成多行）
    final next = normalizeAlbumPersonNames(backfillMissingDates(albums));
    state = next;
    await _store.save(next);
  }

  /// 清空全部专辑数据（重置数据库，仅清空 library.json，不删除源文件）
  Future<void> clearAll() async {
    await _snapshot('reset');
    state = [];
    await _store.save([]);
  }

  /// 导入合并：新专辑在前，按 id 去重；同时按「曲目 URL」匹配旧专辑并继承已有元数据
  /// （解决分组策略变化导致的 id 漂移——同文件换组后不产生重复专辑，并完整保留分类、收藏、刮削标签与播放进度）
  Future<void> mergeNew(List<Album> incoming) async {
    if (incoming.isEmpty) return;

    final oldById = {for (final a in state) a.id: a};
    final oldByTrackUrl = <String, Album>{
      for (final a in state)
        for (final t in a.tracks) t.url: a,
    };

    final mergedIncoming = <Album>[];
    final replacedIds = <String>{};

    for (final fresh in incoming) {
      Album? matchedOld = oldById[fresh.id];
      if (matchedOld == null) {
        for (final t in fresh.tracks) {
          if (oldByTrackUrl.containsKey(t.url)) {
            matchedOld = oldByTrackUrl[t.url];
            break;
          }
        }
      }

      if (matchedOld != null) {
        replacedIds.add(matchedOld.id);
      }
      mergedIncoming.add(fresh.mergeWith(matchedOld));
    }

    final importedIds = {for (final a in mergedIncoming) a.id};
    final newTrackUrls = {
      for (final a in mergedIncoming) ...a.tracks.map((t) => t.url),
    };
    for (final a in state) {
      if (a.tracks.any((t) => newTrackUrls.contains(t.url))) {
        replacedIds.add(a.id);
      }
    }

    final kept = state
        .where((a) => !importedIds.contains(a.id) && !replacedIds.contains(a.id))
        .toList();

    final next = [
      ...mergedIncoming,
      ...kept,
    ];
    await _snapshot('import');
    state = next;
    await _store.save(next);
  }

  /// 单张专辑变换（收藏切换 / 刮削结果回写），变换后整体落盘
  Future<void> updateAlbum(String id, Album Function(Album) transform) async {
    await _snapshot('edit', force: false);
    state = [
      for (final a in state) a.id == id ? transform(a) : a,
    ];
    await _store.save(state);
  }

  /// 批量变换（多选刮削结果回写）
  Future<void> updateAlbums(
    Set<String> ids,
    Album Function(Album) transform,
  ) async {
    await _snapshot('edit', force: false);
    state = [
      for (final a in state) ids.contains(a.id) ? transform(a) : a,
    ];
    await _store.save(state);
  }

  /// 删除专辑（仅从库移除；源文件删除由平台层负责）
  Future<void> removeAlbums(Set<String> ids) async {
    await _snapshot('remove');
    state = state.where((a) => !ids.contains(a.id)).toList();
    await _store.save(state);
  }

  /// 播放进度等运行时变化落盘（不改变列表顺序）；断点三字段随 played 一并写
  Future<void> updatePlayed(
    String id,
    double played, {
    int? resumeTrackIndex,
    double? resumePosition,
    DateTime? lastPlayedAt,
  }) async {
    debugPrint('[Progress] LibraryNotifier.updatePlayed: id=$id, resumeTrackIndex=$resumeTrackIndex, resumePosition=${resumePosition?.toStringAsFixed(1)}s');
    state = [
      for (final a in state)
        a.id == id
            ? a.copyWith(
                played: played,
                resumeTrackIndex: resumeTrackIndex,
                resumePosition: resumePosition,
                lastPlayedAt: lastPlayedAt,
              )
            : a,
    ];
    await _store.save(state);
  }

  /// 不落盘的纯内存更新（避免高频位置更新反复写盘）
  void updatePlayedInMemory(
    String id,
    double played, {
    int? resumeTrackIndex,
    double? resumePosition,
    DateTime? lastPlayedAt,
  }) {
    state = [
      for (final a in state)
        a.id == id
            ? a.copyWith(
                played: played,
                resumeTrackIndex: resumeTrackIndex,
                resumePosition: resumePosition,
                lastPlayedAt: lastPlayedAt,
              )
            : a,
    ];
  }

  Future<void> persist() => _store.save(state);
}

final libraryProvider =
    StateNotifierProvider<LibraryNotifier, List<Album>>((ref) {
  final notifier = LibraryNotifier(
    ref.watch(libraryStoreProvider),
    ref.watch(librarySnapshotsProvider),
  );
  return notifier;
});
