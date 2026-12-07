import 'package:flutter_test/flutter_test.dart';
import 'package:hiko/data/filter.dart';
import 'package:hiko/models/album.dart';

/// 1.99.72：筛选 / 排序 / 搜索对人名脏数据（换行重复）必须归一化。
///
/// 数据层迁移已经清洗过库文件，这里锁的是**消费端兜底**：
/// 第三方导入、备份恢复等路径一旦漏网，筛选点不中、排序把一个社团拆成两组
/// 这类问题不会再悄悄发生。
Album make({
  required String id,
  String artist = '涼花みなせ',
  String albumArtist = 'あくあぽけっと',
  String title = 't',
}) =>
    Album(
      id: id,
      sourcePath: '/tmp/$id',
      title: title,
      artist: artist,
      albumArtist: albumArtist,
      date: DateTime(2026, 1, 1),
    );

List<Album> run(
  List<Album> albums, {
  String query = '',
  String sort = 'recent_desc',
  String? circleFilter,
  String? voiceFilter,
}) =>
    filterAlbums(
      albums: albums,
      view: '本地音声',
      filter: 'all',
      query: query,
      sort: sort,
      circleFilter: circleFilter,
      voiceFilter: voiceFilter,
    );

void main() {
  test('社团筛选命中换行重复的脏字段', () {
    final albums = [
      make(id: 'a', albumArtist: 'あくあぽけっと\nあくあぽけっと\nあくあぽけっと'),
      make(id: 'b', albumArtist: '別の社团'),
    ];
    final out = run(albums, circleFilter: 'あくあぽけっと');
    expect(out.map((a) => a.id), ['a']);
  });

  test('声优筛选命中换行重复的脏字段', () {
    final albums = [
      make(id: 'a', artist: '藍沢夏癒/逢坂成美\n藍沢夏癒/逢坂成美'),
      make(id: 'b', artist: '別の人'),
    ];
    final out = run(albums, voiceFilter: '逢坂成美');
    expect(out.map((a) => a.id), ['a']);
  });

  test('排序不把同一个社团拆成两组（脏字段归一到同一分组键）', () {
    final albums = [
      make(id: 'clean', albumArtist: 'あくあぽけっと', title: 'b'),
      make(id: 'dirty', albumArtist: 'あくあぽけっと\nあくあぽけっと', title: 'a'),
    ];
    final out = run(albums, sort: 'artist_asc');
    // 两张同社团 → 同组，组内按标题自然升序（a 在 b 前）
    expect(out.map((a) => a.id), ['dirty', 'clean']);
  });

  test('排序：脏社团与干净社团算同一组，专辑数合并计数', () {
    final albums = [
      make(id: 'd1', albumArtist: 'X\nX'),
      make(id: 'd2', albumArtist: 'X'),
      make(id: 'other', albumArtist: 'Y'),
    ];
    final out = run(albums, sort: 'artist_asc');
    // X 组 2 张排前面，Y 组 1 张排后面
    expect(out.map((a) => a.id).take(2).toSet(), {'d1', 'd2'});
    expect(out.last.id, 'other');
  });

  test('搜索命中清洗后的声优串', () {
    final albums = [
      make(id: 'a', artist: '藍沢夏癒/逢坂成美\n藍沢夏癒/逢坂成美'),
      make(id: 'b', artist: '別の人'),
    ];
    expect(run(albums, query: '逢坂成美').map((a) => a.id), ['a']);
  });

  test('干净数据行为不变（回归锁）', () {
    final albums = [
      make(id: 'a', albumArtist: 'A'),
      make(id: 'b', albumArtist: 'B'),
    ];
    expect(run(albums, circleFilter: 'A').map((a) => a.id), ['a']);
    expect(run(albums, sort: 'artist_asc').map((a) => a.id), ['a', 'b']);
  });
}
