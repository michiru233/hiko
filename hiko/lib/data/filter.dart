import '../models/album.dart';
import '../utils/natural_compare.dart';
import '../utils/person_names.dart';

/// 搜索/筛选/排序（对应旧版 app.js filtered()）。
/// 纯函数便于单测；「未听完」用累计进度 < 总时长判定（修正旧版用曲目数比较的怪癖）。
List<Album> filterAlbums({
  required List<Album> albums,
  required String view, // 本地音声 / 最近添加 / 最近播放 / 正在播放 / 收藏夹 / 分类名
  required String filter, // all / unplayed / favorite
  required String query,
  required String sort, // recent_desc / recent_asc（按 Album.date 添加时间）/ title_asc / title_desc / duration_desc / duration_asc
  String? circleFilter, // 社团（albumArtist）点选筛选，详情页胶囊回传（1.77）
  String? voiceFilter, // 声优（artist）点选筛选；与 circleFilter 同时至多一个非空
  String? tagFilter, // 刮削标签点选筛选（1.99.15）：tags 精确匹配，与视图/过滤叠加
}) {
  final q = query.trim().toLowerCase();
  final result = albums.where((a) {
    if (view == '收藏夹' && !a.favorite) return false;
    // 「最近播放」（1.99.3）只收播过的：lastPlayedAt 是唯一判据
    if (view == '最近播放' && a.lastPlayedAt == null) return false;
    // 内置视图（本地音声 / 最近添加 / 最近播放 / 正在播放 / 收藏夹）之外，
    // 所有其它名称均视为分类视图，按 genre 匹配
    if (view != '本地音声' &&
        view != '最近添加' &&
        view != '最近播放' &&
        view != '正在播放' &&
        view != '收藏夹') {
      if (a.genre != view) return false;
    }
    if (filter == 'unplayed' && a.played >= a.totalDuration) return false;
    if (filter == 'favorite' && !a.favorite) return false;
    // 详情页胶囊回传的社团/声优点选筛选：contains 匹配容忍旧库数据里的尾随空格。
    // 1.99.72：两端都走人名清洗 —— 源标签里的换行重复（ID3 多值帧）会让
    // `あくあぽけっと\nあくあぽけっと` 这种串既匹配不上单个社团名，也让排序分组错乱。
    final cf = circleFilter?.trim();
    final vf = voiceFilter?.trim();
    if (cf != null && cf.isNotEmpty && !cleanCircleName(a.albumArtist).contains(cf)) {
      return false;
    }
    if (vf != null && vf.isNotEmpty && !cleanVoiceNames(a.artist).contains(vf)) {
      return false;
    }
    final tf = tagFilter?.trim();
    if (tf != null && tf.isNotEmpty && !a.tags.contains(tf)) return false;
    if (q.isNotEmpty) {
      final haystack = [a.title, cleanVoiceNames(a.artist), a.group, a.genre];
      if (!haystack.any((v) => v.toLowerCase().contains(q))) return false;
    }
    return true;
  }).toList();

  // 「最近播放」视图固定按播放时间倒序（1.99.3）：该视图的意义就是「按什么播过
  // 来排」，排序下拉在这里不生效。断点数据只存在本地库，在线作品不入库，天然不混。
  // 1.99.69：放在 switch 之前 —— 原先放在末尾，`recent_asc` 提前 return 会绕过它，
  // 导致该视图选「最早添加」时按库数组倒序显示。
  if (view == '最近播放') {
    result.sort((a, b) {
      final la = a.lastPlayedAt;
      final lb = b.lastPlayedAt;
      if (la == null && lb == null) return 0;
      if (la == null) return 1;
      if (lb == null) return -1;
      final cmp = lb.compareTo(la);
      if (cmp != 0) return cmp;
      return naturalCompare(a.title, b.title);
    });
    return result;
  }

  switch (sort) {
    case 'title':
    case 'title_asc':
      // 标题 A-Z 正序
      result.sort((a, b) => naturalCompare(a.title, b.title));
      break;
    case 'title_desc':
      // 标题 Z-A 倒序
      result.sort((a, b) => naturalCompare(b.title, a.title));
      break;
    case 'artist_asc':
      // 专辑艺术家排序：专辑数多的艺术家整组排前面（专辑数按全库入参计，不受当前筛选影响）；
      // 同数按艺术家名自然升序；albumArtist 优先、为空回退 artist，皆空排最后；同艺术家内按标题自然排序升序。
      // 分组键走人名清洗（1.99.72）：旧库里的尾随空格与换行重复都会把同一个
      // 社团拆成多组 —— `あくあぽけっと\nあくあぽけっと` 会被当成另一个艺术家。
      // 清洗是幂等纯函数，但比较器里会重复调用，按 id 缓存一份。
      String artistKey(Album a) => a.albumArtist.isNotEmpty
          ? cleanCircleName(a.albumArtist)
          : cleanVoiceNames(a.artist);
      final keyCache = <String, String>{};
      String keyOf(Album a) => keyCache.putIfAbsent(a.id, () => artistKey(a));
      final artistCounts = <String, int>{};
      for (final a in albums) {
        final key = keyOf(a);
        if (key.isNotEmpty) artistCounts[key] = (artistCounts[key] ?? 0) + 1;
      }
      result.sort((a, b) {
        final keyA = keyOf(a);
        final keyB = keyOf(b);
        if (keyA.isEmpty && keyB.isEmpty) {
          return naturalCompare(a.title, b.title);
        }
        if (keyA.isEmpty) return 1;
        if (keyB.isEmpty) return -1;
        final countCmp = (artistCounts[keyB] ?? 0).compareTo(artistCounts[keyA] ?? 0);
        if (countCmp != 0) return countCmp;
        final cmp = naturalCompare(keyA, keyB);
        if (cmp != 0) return cmp;
        return naturalCompare(a.title, b.title);
      });
      break;
    case 'duration':
    case 'duration_desc':
      // 时长由长到短（降序）：总时长秒数降序；相同按曲目数降序
      result.sort((a, b) {
        final cmp = b.totalDuration.compareTo(a.totalDuration);
        if (cmp != 0) return cmp;
        return b.duration.compareTo(a.duration);
      });
      break;
    case 'rating_desc':
      // 评分优先：星级高在前，未评分(0)排最后；同星按标题自然升序（1.48）
      result.sort((a, b) {
        final cmp = b.rating.compareTo(a.rating);
        if (cmp != 0) return cmp;
        return naturalCompare(a.title, b.title);
      });
      break;
    case 'duration_asc':
      // 时长由短到长（升序）：总时长秒数升序；相同按曲目数升序
      result.sort((a, b) {
        final cmp = a.totalDuration.compareTo(b.totalDuration);
        if (cmp != 0) return cmp;
        return a.duration.compareTo(b.duration);
      });
      break;
    case 'recent_asc':
      // 最早添加在前：按 Album.date 升序（1.99.69 起真的看时间）
      _sortByDate(result, ascending: true);
      break;
    case 'recent':
    case 'recent_desc':
    default:
      // 最近添加在前：按 Album.date 降序；未知 sort 值沿用旧语义
      _sortByDate(result, ascending: false);
      break;
  }

  return result;
}

/// 按「添加时间」排序。
///
/// Dart 的 `List.sort` 不保证稳定，而老库迁移与同批导入都可能产生相同毫秒值 ——
/// 必须用「入参下标」兜底，否则同时间专辑的相对次序会随排序实现抖动。
void _sortByDate(List<Album> result, {required bool ascending}) {
  final order = List<int>.generate(result.length, (i) => i);
  order.sort((i, j) {
    final cmp = ascending
        ? result[i].date.compareTo(result[j].date)
        : result[j].date.compareTo(result[i].date);
    if (cmp != 0) return cmp;
    // 两个方向都用下标升序：同时刻退化为入参顺序
    return i.compareTo(j);
  });
  final sorted = <Album>[for (final i in order) result[i]];
  result
    ..clear()
    ..addAll(sorted);
}

/// 排序/过滤结果缓存（1.48）：列表实例与全部参数不变时直接复用上次结果。
/// 大库（数万张）下每次 rebuild 全量重算（含 artist_asc 的全库计数）会拖慢
/// 搜索与筛选交互——缓存键含入参列表的对象身份（identity）：
/// LibraryNotifier 的每次状态更新都会生成新 List 实例，天然失效，无陈旧风险。
class FilterAlbumsMemo {
  List<Album>? _lastAlbums; // 仅用于 identity 比较，不作为内容来源
  String? _lastView;
  String? _lastFilter;
  String? _lastQuery;
  String? _lastSort;
  String? _lastCircle;
  String? _lastVoice;
  String? _lastTag;
  List<Album>? _result;
  int hits = 0; // 缓存命中计数（测试观测用）

  List<Album> get({
    required List<Album> albums,
    required String view,
    required String filter,
    required String query,
    required String sort,
    String? circleFilter,
    String? voiceFilter,
    String? tagFilter,
  }) {
    if (identical(_lastAlbums, albums) &&
        _lastView == view &&
        _lastFilter == filter &&
        _lastQuery == query &&
        _lastSort == sort &&
        _lastCircle == circleFilter &&
        _lastVoice == voiceFilter &&
        _lastTag == tagFilter) {
      hits++;
      return _result!;
    }
    final result = filterAlbums(
      albums: albums,
      view: view,
      filter: filter,
      query: query,
      sort: sort,
      circleFilter: circleFilter,
      voiceFilter: voiceFilter,
      tagFilter: tagFilter,
    );
    _lastAlbums = albums;
    _lastView = view;
    _lastFilter = filter;
    _lastQuery = query;
    _lastSort = sort;
    _lastCircle = circleFilter;
    _lastVoice = voiceFilter;
    _lastTag = tagFilter;
    _result = result;
    return result;
  }
}

/// 全库刮削标签聚合（1.99.15 本地标签筛选）：按使用数倒序，同数按名称自然升序。
/// 空白标签跳过；trim 容忍旧库数据尾随空格。
List<(String, int)> aggregateTags(List<Album> albums) {
  final counts = <String, int>{};
  for (final a in albums) {
    for (final t in a.tags) {
      final key = t.trim();
      if (key.isEmpty) continue;
      counts[key] = (counts[key] ?? 0) + 1;
    }
  }
  final entries = counts.entries.toList()
    ..sort((x, y) {
      final byCount = y.value.compareTo(x.value);
      if (byCount != 0) return byCount;
      return naturalCompare(x.key, y.key);
    });
  return [for (final e in entries) (e.key, e.value)];
}
