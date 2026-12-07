import 'package:flutter_test/flutter_test.dart';
import 'package:hiko/data/person_name_backfill.dart';
import 'package:hiko/models/album.dart';

Album make({
  String id = 'a',
  String artist = '涼花みなせ',
  String albumArtist = 'あくあぽけっと',
  DateTime? date,
}) =>
    Album(
      id: id,
      sourcePath: '/tmp/$id',
      title: 't$id',
      artist: artist,
      albumArtist: albumArtist,
      date: date ?? DateTime(2026, 1, 1),
    );

void main() {
  test('全库干净时返回 identical（不触发写盘）', () {
    final albums = [make(id: 'a'), make(id: 'b')];
    expect(identical(normalizeAlbumPersonNames(albums), albums), isTrue);
  });

  test('空库返回 identical', () {
    final albums = <Album>[];
    expect(identical(normalizeAlbumPersonNames(albums), albums), isTrue);
  });

  test('社团换行重复被合并成一颗（用户报告的实况）', () {
    final out = normalizeAlbumPersonNames([
      make(albumArtist: 'あくあぽけっと\nあくあぽけっと\nあくあぽけっと'),
    ]);
    expect(out.single.albumArtist, 'あくあぽけっと');
    expect(out.single.albumArtist.contains('\n'), isFalse);
  });

  test('声优换行重复被拆分去重', () {
    final out = normalizeAlbumPersonNames([
      make(artist: '藍沢夏癒/逢坂成美\n藍沢夏癒/逢坂成美'),
    ]);
    expect(out.single.artist, '藍沢夏癒、逢坂成美');
  });

  test('只改动有脏数据的条目，其余条目保持同一实例', () {
    final clean = make(id: 'clean');
    final dirty = make(id: 'dirty', albumArtist: 'A\nA');
    final out = normalizeAlbumPersonNames([clean, dirty]);
    expect(identical(out[0], clean), isTrue);
    expect(identical(out[1], dirty), isFalse);
    expect(out[1].albumArtist, 'A');
  });

  test('幂等：清洗过之后再调用返回 identical', () {
    final once = normalizeAlbumPersonNames([make(albumArtist: 'A\nA\nB')]);
    expect(identical(normalizeAlbumPersonNames(once), once), isTrue);
  });

  test('不动标题/社团单值等其它字段', () {
    final src = make(albumArtist: 'A\nA');
    final out = normalizeAlbumPersonNames([src]).single;
    expect(out.title, src.title);
    expect(out.id, src.id);
    expect(out.sourcePath, src.sourcePath);
    expect(out.date, src.date);
  });

  test('空社团保持空（不凭空造出「本地导入」）', () {
    final out = normalizeAlbumPersonNames([make(albumArtist: '')]);
    expect(out.single.albumArtist, '');
    expect(identical(out.single, out.single), isTrue);
  });
}
