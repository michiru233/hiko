import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hiko/ui/widgets/detail_kit.dart';

/// 1.99.72：曲目行长标题。
///
/// 两件事：
/// 1. **展开行高自适应** —— 1.99.12 的「点标题展开全文」在行高硬钉 56dp 时
///    会被静默裁掉（探针实测展开后行高不变、不报 overflow，等于点了没反应）。
///    现在 `minHeight: 56`，折叠态仍是 56（既有布局锁不破），展开后随内容撑高。
/// 2. **正在播放行跑马灯** —— 只有 `active` 行、且两行放不下时才滚；
///    暂停即停滚；`RepaintBoundary` 必须包住（位移每帧都变）。
const long = '第「04-1」章【俺くん視点】陽キャなら出会って10分で即ハメも当たり前'
    'の超絶テクニシャンな裏垢変態姉妹による濃厚サービス';

Widget host(Widget child) => MaterialApp(
      home: Scaffold(body: SizedBox(width: 360, child: child)),
    );

Widget row({
  String name = long,
  bool active = false,
  bool playing = false,
}) =>
    HikoTrackRowM3E(
      name: name,
      durationSeconds: 1079,
      active: active,
      playing: playing,
      onTap: () {},
    );

Finder marquee() => find.byKey(const ValueKey<String>('hiko-track-marquee'));

double rowHeight(WidgetTester tester) =>
    tester.getSize(find.byType(HikoTrackRowM3E)).height;

double marqueeOffset(WidgetTester tester) {
  final t = tester.widget<Transform>(find
      .descendant(of: marquee(), matching: find.byType(Transform))
      .first);
  return t.transform.getTranslation().x;
}

void main() {
  testWidgets('折叠态行高恒为 56（既有布局锁不破）', (tester) async {
    await tester.pumpWidget(host(row()));
    await tester.pumpAndSettle();
    expect(rowHeight(tester), 56);
  });

  testWidgets('点标题展开后行高撑高，不再被裁', (tester) async {
    await tester.pumpWidget(host(row()));
    await tester.pumpAndSettle();
    expect(rowHeight(tester), 56);

    await tester.tap(find.text(long));
    await tester.pumpAndSettle();

    expect(rowHeight(tester), greaterThan(56));
    expect(tester.takeException(), isNull);
    final txt = tester.widget<Text>(find.text(long));
    expect(txt.maxLines, isNull);
    expect(txt.overflow, isNull);
  });

  testWidgets('再点一次收起回 56', (tester) async {
    await tester.pumpWidget(host(row()));
    await tester.pumpAndSettle();
    await tester.tap(find.text(long));
    await tester.pumpAndSettle();
    expect(rowHeight(tester), greaterThan(56));

    await tester.tap(find.text(long));
    await tester.pumpAndSettle();
    expect(rowHeight(tester), 56);
  });

  testWidgets('非播放行不跑马灯（哪怕标题超长）', (tester) async {
    await tester.pumpWidget(host(row(active: false, playing: true)));
    await tester.pumpAndSettle();
    expect(marquee(), findsNothing);
  });

  testWidgets('播放行 + 两行放不下 → 跑马灯，且包 RepaintBoundary', (tester) async {
    await tester.pumpWidget(host(row(active: true, playing: true)));
    await tester.pump();
    expect(marquee(), findsOneWidget);
    expect(
      find.descendant(of: marquee(), matching: find.byType(RepaintBoundary)),
      findsOneWidget,
    );
    expect(rowHeight(tester), 56);
  });

  testWidgets('播放行 + 短标题 → 不跑马灯', (tester) async {
    await tester.pumpWidget(host(row(name: '短い', active: true, playing: true)));
    await tester.pumpAndSettle();
    expect(marquee(), findsNothing);
  });

  testWidgets('播放中会滚：600ms 走约 24px（40px/s）', (tester) async {
    await tester.pumpWidget(host(row(active: true, playing: true)));
    await tester.pump();
    final start = marqueeOffset(tester);
    await tester.pump(const Duration(milliseconds: 600));
    final moved = start - marqueeOffset(tester);
    expect(moved, greaterThan(20));
    expect(moved, lessThan(28));
  });

  testWidgets('暂停即停滚，偏移保持不跳回起点', (tester) async {
    await tester.pumpWidget(host(row(active: true, playing: true)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    await tester.pumpWidget(host(row(active: true, playing: false)));
    await tester.pump();
    final paused = marqueeOffset(tester);
    await tester.pump(const Duration(milliseconds: 800));
    expect(marqueeOffset(tester), paused);
  });

  testWidgets('跑马灯行不拦截点击（点得动播放）', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 360,
          child: HikoTrackRowM3E(
            name: long,
            durationSeconds: 1079,
            active: true,
            playing: true,
            onTap: () => taps++,
          ),
        ),
      ),
    )));
    await tester.pump();
    await tester.tap(find.text(long));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('系统「减弱动态效果」时完全不滚', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: host(row(active: true, playing: true)),
    ));
    await tester.pump();
    // 退回左对齐截断：没有跑马灯位移层
    expect(
      find.descendant(of: marquee(), matching: find.byType(Transform)),
      findsNothing,
    );
  });
}
