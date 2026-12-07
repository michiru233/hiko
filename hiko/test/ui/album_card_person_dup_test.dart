import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hiko/data/settings_store.dart';
import 'package:hiko/models/album.dart';
import 'package:hiko/ui/theme.dart';
import 'package:hiko/ui/widgets/album_card.dart';

/// 1.99.72：人名字段的换行重复（源标签脏数据）在卡片上必须只渲染一颗、单行。
///
/// 用户报告的实况：RJ01699926 的 TPE2 = `あくあぽけっと\nあくあぽけっと\nあくあぽけっと`，
/// 卡片把它塞进一颗胶囊的 `Text(softWrap: true)` → 一颗胶囊里三行重复文字。
/// 数据层（scanner / load 迁移）已经清洗过，这里锁**渲染层兜底**：
/// 就算某条路径漏网（第三方导入、备份恢复），卡片也不许再渲染出换行。
void main() {
  Widget host(Album album) => MaterialApp(
        theme: buildHikoTheme(AppSettings(theme: 'dark')),
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 190,
            child: AlbumCard(
              album: album,
              multiMode: false,
              selected: false,
              onTap: () {},
              onContextMenu: null,
            ),
          ),
        ),
      );

  Album album({
    String artist = 'みもりあいの/来夢ふらん',
    String albumArtist = 'あくあぽけっと\nあくあぽけっと\nあくあぽけっと',
  }) =>
      Album(
        id: 'local-dup',
        sourcePath: '/tmp/rj01699926',
        title: '【すぐ済ませたいけど、ちゃんと気持ち良く射精したい貴方へ】',
        artist: artist,
        albumArtist: albumArtist,
        rjCode: 'RJ01699926',
        totalDuration: 5160,
        duration: 8,
        date: DateTime(2026),
      );

  testWidgets('社团三行重复 → 只渲染一颗胶囊且不含换行', (tester) async {
    await tester.pumpWidget(host(album()));
    await tester.pumpAndSettle();

    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .where((d) => d.contains('あくあぽけっと'))
        .toList();

    // 清洗后是单值，一颗胶囊、一个不含换行的 Text
    expect(texts, ['あくあぽけっと']);
    expect(texts.single.contains('\n'), isFalse);
  });

  testWidgets('声优换行重复 → 去重后仍是一行', (tester) async {
    await tester.pumpWidget(host(album(
      artist: '藍沢夏癒/逢坂成美\n藍沢夏癒/逢坂成美',
      albumArtist: 'おいなりボイス',
    )));
    await tester.pumpAndSettle();

    final all = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .toList();
    // 没有任何一个 Text 含换行
    expect(all.any((d) => d.contains('\n')), isFalse);
    // 两个人各一颗胶囊，重复的那份被去掉
    expect(all.where((d) => d == '藍沢夏癒').length, 1);
    expect(all.where((d) => d == '逢坂成美').length, 1);
  });

  testWidgets('社团与声优相同时不重复占位（1.44 去重语义不破）', (tester) async {
    await tester.pumpWidget(host(album(
      artist: 'あくあぽけっと',
      albumArtist: 'あくあぽけっと\nあくあぽけっと',
    )));
    await tester.pumpAndSettle();

    final count = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .where((d) => d == 'あくあぽけっと')
        .length;
    expect(count, 1);
  });

  testWidgets('干净数据不受影响（回归锁）', (tester) async {
    await tester.pumpWidget(host(album(
      artist: '涼花みなせ',
      albumArtist: 'バイコーンの森',
    )));
    await tester.pumpAndSettle();

    final all = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .toList();
    expect(all, contains('涼花みなせ'));
    expect(all, contains('バイコーンの森'));
  });
}
