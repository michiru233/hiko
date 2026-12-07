import '../models/album.dart';
import '../utils/person_names.dart';

/// 清洗库里人名字段的换行重复（1.99.72）。
///
/// 为什么需要：ID3 多值帧被 tagging 工具 join 成换行是真实存在的脏数据
/// （实测 RJ01699926 的 TPE2 = `あくあぽけっと\nあくあぽけっと\nあくあぽけっと`、
/// RJ01727329 的 TPE1 = `藍沢夏癒/逢坂成美/御子柴泉\n…`）。`normalizeTag` 只 trim
/// 首尾，保留中间换行，于是：
///
/// - 卡片把整串塞进一颗胶囊的 `Text(softWrap: true)` → 渲染成三行重复文字；
/// - `filter.dart` 的社团筛选 `albumArtist.contains()` 拿到带换行的串；
/// - 按艺术家排序的分组键同样带换行，同一个社团会被拆成多组。
///
/// 清洗规则与写入路径（`scanner.dart`）完全一致：声优走 [cleanVoiceNames]
/// （按分隔符拆 + 去重保序 + 顿号连接），社团走 [cleanCircleName]
/// （单值语义：换行切开、去重后合回**一颗**胶囊）。
///
/// 返回 `identical` 于入参表示「没有任何条目需要清洗」，调用方据此避免每次启动写盘。
/// 幂等：清洗过之后再调用不会产生新值。
List<Album> normalizeAlbumPersonNames(List<Album> albums) {
  if (albums.isEmpty) return albums;

  var changed = false;
  final out = <Album>[];
  for (final a in albums) {
    final artist = cleanVoiceNames(a.artist);
    final circle = cleanCircleName(a.albumArtist);
    if (artist == a.artist && circle == a.albumArtist) {
      out.add(a);
    } else {
      changed = true;
      out.add(a.copyWith(artist: artist, albumArtist: circle));
    }
  }
  return changed ? out : albums;
}
