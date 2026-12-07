/// 声优/社团人名拆分（1.77 移动端详情页同款分隔符语义，1.81 抽出共享供抽屉胶囊用）。
library;

/// 声优串分隔符：顿号/逗号/斜杠/分号/反斜杠/竖线/中点（中日输入习惯全覆盖）
///
/// 1.87 追加 `\` `＼` `|` `｜` `・`(U+30FB) `･`(U+FF65)：
/// 标签里多声优常用反斜杠与中点分隔，缺了会把「柚木つばめ \ 逢坂成美」当成一个人。
/// 已知权衡：`・` 也可能是单人名内部字符（外国人名 エマ・ワトソン），
/// 会误拆成两人——音声标签里作分隔符的频率远高于此，用户已裁决接受该误伤。
/// 注意 U+00B7（`·`，拉丁中点）**不在**集合内：既有测试钉其为名字内部字符。
///
/// 1.99.72 追加换行（`\n` `\r`）：ID3 多值帧被 tagging 工具 join 成换行是真实存在的
/// （实测 RJ01699926 的 TPE2 = `あくあぽけっと\nあくあぽけっと\nあくあぽけっと`），
/// 缺了换行会把「两行重复的同一个人」当成一个含换行的名字，卡片上渲染成多行重复文字。
final voiceSplitPattern =
    RegExp(r'[、，,／/;；\\＼|｜・･\n\r]');

/// 把声优串拆成逐人名单（去空白、滤空项）；社团名不做拆分（社团是单值）。
///
/// **不去重**：这是底层拆分，重复值由 [cleanVoiceNames] 在展示/落盘层统一处理。
List<String> splitVoiceNames(String artist) => artist
    .split(voiceSplitPattern)
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

/// 把声优串里的分隔符统一成顿号（卡片胶囊 / 抽屉灰字行用）：
/// 这两个位置按 1.87 裁决**不拆成多个胶囊**，只归一化分隔符保证观感一致。
/// 单人串原样返回；空串返回空串。
///
/// **不去重**：保留 1.87 以来的既有语义（测试钉死）。要连重复一起清掉用
/// [cleanVoiceNames]。
String normalizeVoiceSeparators(String artist) =>
    splitVoiceNames(artist).join('、');

/// 按首次出现顺序去重（大小写与空白敏感：人名不做模糊等价，避免把
/// 「あむ」与「あむ 」之外的真实差异抹掉）。
List<String> _dedupeKeepOrder(Iterable<String> items) {
  final seen = <String>{};
  return <String>[for (final s in items) if (seen.add(s)) s];
}

/// 声优串清洗（1.99.72）：换行/分隔符拆分 → **去重（保序）** → 顿号连接。
///
/// 落盘与展示共用这一份，保证「库里存的」与「卡片显示的」永远一致。
/// 幂等：已清洗过的串原样返回。
/// 空串返回空串。
String cleanVoiceNames(String artist) =>
    _dedupeKeepOrder(splitVoiceNames(artist)).join('、');

/// 社团名清洗（1.99.72）：社团是**单值**字段，换行按分隔符切开、去重后
/// 用顿号合回一个串 —— 一颗胶囊，绝不因为源标签重复而渲染成多行/多颗。
///
/// 实测脏数据：RJ01699926 的 TPE2 = `あくあぽけっと\nあくあぽけっと\nあくあぽけっと`
/// → 清洗后 `あくあぽけっと`。真正多社团（`A\nB`）→ `A、B`，仍是一颗胶囊。
/// 幂等；空串返回空串。
String cleanCircleName(String circle) =>
    _dedupeKeepOrder(splitVoiceNames(circle)).join('、');
