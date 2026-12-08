import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/search_history_store.dart';

import '../helpers/fake_secure_storage.dart';

/// 707：搜索历史 store——写入/去重置顶/上限/单删/全清/损坏容错。
void main() {
  test('上限 10 + 去重置顶', () async {
    final store = SearchHistoryStore(storage: FakeSecureStorage());
    for (var i = 0; i < 12; i++) {
      await store.add('词$i');
    }
    expect(store.entries.length, 10);
    expect(store.entries.first, '词11', reason: '最新在前');
    expect(store.entries.last, '词2', reason: '最旧被挤掉');

    await store.add('词5');
    expect(store.entries.first, '词5', reason: '重复词提到最前');
    expect(store.entries.where((e) => e == '词5').length, 1,
        reason: '去重只留一条');
  });

  test('单条删除 / 全部清空', () async {
    final store = SearchHistoryStore(storage: FakeSecureStorage());
    await store.add('电影');
    await store.add('剧集');
    expect(store.entries, ['剧集', '电影']);

    await store.remove('剧集');
    expect(store.entries, ['电影']);

    await store.clear();
    expect(store.entries, isEmpty);
  });

  test('空词/纯空格不记录', () async {
    final store = SearchHistoryStore(storage: FakeSecureStorage());
    await store.add('');
    await store.add('   ');
    expect(store.entries, isEmpty);
  });

  test('损坏 JSON 容错为空', () async {
    final mem = FakeSecureStorage();
    mem.data[SearchHistoryStore.storageKey] = 'not-json';
    final store = SearchHistoryStore(storage: mem);
    await store.load();
    expect(store.entries, isEmpty);
  });
}
