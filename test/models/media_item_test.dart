import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/media_item.dart';

void main() {
  group('MediaItem.premiereDate 解析', () {
    test('PremiereDate ISO 字符串解析为 DateTime', () {
      final item = MediaItem.fromJson({
        'Id': 'e1',
        'Name': '第1集',
        'Type': 'Episode',
        'PremiereDate': '2022-03-31T00:00:00.0000000Z',
      });

      expect(item.premiereDate, isNotNull);
      expect(item.premiereDate!.year, 2022);
      expect(item.premiereDate!.month, 3);
      expect(item.premiereDate!.day, 31);
    });

    test('缺 PremiereDate 字段 → null', () {
      final item = MediaItem.fromJson({
        'Id': 'e1',
        'Name': '第1集',
        'Type': 'Episode',
      });
      expect(item.premiereDate, isNull);
    });

    test('seriesId 解析（Episode 类型，Emby SeriesId 字段）', () {
      final item = MediaItem.fromJson({
        'Id': 'e1',
        'Name': '第1集',
        'Type': 'Episode',
        'SeriesId': 's1',
      });
      expect(item.seriesId, 's1');
      expect(item.isEpisode, isTrue);
    });

    test('seriesId 缺失 → null', () {
      final item = MediaItem.fromJson({
        'Id': 'e1',
        'Name': '第1集',
        'Type': 'Episode',
      });
      expect(item.seriesId, isNull);
    });

    test('非法日期字符串 → null 不抛错', () {
      final item = MediaItem.fromJson({
        'Id': 'e1',
        'Name': '第1集',
        'Type': 'Episode',
        'PremiereDate': 'not-a-date',
      });
      expect(item.premiereDate, isNull);
    });
  });

  group('季/集字段', () {
    test('IndexNumber/ParentIndexNumber 解析', () {
      final item = MediaItem.fromJson({
        'Id': 'e1',
        'Name': '失败会传染',
        'Type': 'Episode',
        'IndexNumber': 1,
        'ParentIndexNumber': 3,
      });

      expect(item.isEpisode, isTrue);
      expect(item.indexNumber, 1);
      expect(item.parentIndexNumber, 3);
    });

    test('Season 类型 isSeries 为 false、childCount 可用', () {
      final season = MediaItem.fromJson({
        'Id': 'sea1',
        'Name': '第1季',
        'Type': 'Season',
        'IndexNumber': 1,
        'ChildCount': 6,
      });

      expect(season.isSeries, isFalse);
      expect(season.indexNumber, 1);
      expect(season.childCount, 6);
    });
  });

  group('logoUrl（标题艺术字 ImageTags.Logo）', () {
    test('有 Logo tag + serverUrl → Logo 图 URL', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '完美世界',
        'Type': 'Movie',
        'ImageTags': {'Primary': 'p1', 'Logo': 'L1'},
      }, serverUrl: 'https://emby.test');
      expect(item.logoUrl, 'https://emby.test/Items/m1/Images/Logo?tag=L1');
    });

    test('无 Logo tag → null（hero 回退文字片名）', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '完美世界',
        'Type': 'Movie',
        'ImageTags': {'Primary': 'p1'},
      }, serverUrl: 'https://emby.test');
      expect(item.logoUrl, isNull);
    });

    test('有 Logo tag 但无 serverUrl → null（buildUrl 无基址）', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '完美世界',
        'Type': 'Movie',
        'ImageTags': {'Logo': 'L1'},
      });
      expect(item.logoUrl, isNull);
    });
  });

  group('收藏态 UserData.IsFavorite 解析', () {
    test('UserData.IsFavorite=true → isFavorite=true', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '电影',
        'Type': 'Movie',
        'UserData': {'IsFavorite': true},
      });
      expect(item.isFavorite, isTrue);
    });

    test('缺 UserData / IsFavorite → isFavorite=false', () {
      expect(
        MediaItem.fromJson({'Id': 'm1', 'Name': '电影', 'Type': 'Movie'})
            .isFavorite,
        isFalse,
      );
      expect(
        MediaItem.fromJson({
          'Id': 'm1',
          'Name': '电影',
          'Type': 'Movie',
          'UserData': <String, dynamic>{},
        }).isFavorite,
        isFalse,
      );
    });
  });

  group('已观看态 UserData.Played 解析', () {
    test('UserData.Played=true → isWatched=true', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '电影',
        'Type': 'Movie',
        'UserData': {'Played': true},
      });
      expect(item.isWatched, isTrue);
    });

    test('缺 UserData / Played → isWatched=false', () {
      expect(
        MediaItem.fromJson({'Id': 'm1', 'Name': '电影', 'Type': 'Movie'})
            .isWatched,
        isFalse,
      );
      expect(
        MediaItem.fromJson({
          'Id': 'm1',
          'Name': '电影',
          'Type': 'Movie',
          'UserData': <String, dynamic>{},
        }).isWatched,
        isFalse,
      );
    });
  });

  group('续播进度 UserData 解析', () {
    test('PlaybackPositionTicks → playbackPositionMs，PlayedPercentage 透传', () {
      final item = MediaItem.fromJson({
        'Id': 'e1',
        'Name': '第1集',
        'Type': 'Episode',
        'UserData': {
          'PlaybackPositionTicks': 1690000000, // 169s
          'PlayedPercentage': 12.5,
          'Played': false,
        },
      });
      expect(item.playbackPositionMs, 169000);
      expect(item.playedPercentage, 12.5);
      expect(item.isWatched, isFalse);
    });

    test('缺字段 → 0', () {
      final item =
          MediaItem.fromJson({'Id': 'm1', 'Name': '电影', 'Type': 'Movie'});
      expect(item.playbackPositionMs, 0);
      expect(item.playedPercentage, 0.0);
    });
  });

  group('媒体信息字段解析', () {
    test('ProviderIds/Studios/Path/DateCreated/ExternalUrls', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '电影',
        'Type': 'Movie',
        'ProviderIds': {'Imdb': 'tt123', 'Tmdb': '456'},
        'Studios': [
          {'Name': 'Netflix'}
        ],
        'Path': '/media/x.mkv',
        'DateCreated': '2026-06-12T19:00:00.000Z',
        'ExternalUrls': [
          {'Name': 'IMDb', 'Url': 'https://www.imdb.com/title/tt123/'}
        ],
      });
      expect(item.providerIds['Imdb'], 'tt123');
      expect(item.studios, ['Netflix']);
      expect(item.path, '/media/x.mkv');
      expect(item.dateCreated, isNotNull);
      expect(item.externalUrls.single.name, 'IMDb');
    });

    test('MediaStream 编解码细节字段', () {
      final s = MediaStream.fromJson({
        'Type': 'Video',
        'Codec': 'hevc',
        'Profile': 'Main 10',
        'Level': 150,
        'BitDepth': 10,
        'PixelFormat': 'yuv420p10le',
        'RefFrames': 1,
        'RealFrameRate': 23.976025,
        'IsInterlaced': false,
        'Width': 1920,
        'Height': 1080,
        'VideoRange': 'HDR',
      });
      expect(s.profile, 'Main 10');
      expect(s.level, 150);
      expect(s.bitDepth, 10);
      expect(s.pixelFormat, 'yuv420p10le');
      expect(s.refFrames, 1);
      expect(s.frameRate, closeTo(23.976025, 1e-6));
      expect(s.isInterlaced, isFalse);
    });
  });

  group('MediaItem.runtimeText 时长格式', () {
    MediaItem withTicks(int? ticks) =>
        MediaItem(id: 'm1', name: 'x', type: 'Movie', runTimeTicks: ticks);

    test('1h39m → 1 h 39m（分钟除数修正，原 6s 误算成 390m）', () {
      expect(withTicks(59400000000).runtimeText, '1 h 39m');
    });

    test('53min 无小时 → 53 min', () {
      expect(withTicks(31800000000).runtimeText, '53 min');
    });

    test('整点 1h0m', () {
      expect(withTicks(36000000000).runtimeText, '1 h 0m');
    });

    test('空/非法 → null', () {
      expect(withTicks(null).runtimeText, isNull);
      expect(withTicks(0).runtimeText, isNull);
    });
  });

  group('Chapters（片头/片尾章节）', () {
    test('解析 StartPositionTicks/Name/MarkerType', () {
      final item = MediaItem.fromJson({
        'Id': 'ep-1',
        'Name': 'E1',
        'Type': 'Episode',
        'Chapters': [
          {
            'StartPositionTicks': 10000000,
            'Name': 'Intro',
            'MarkerType': 'IntroStart',
          },
          {
            'StartPositionTicks': 900000000,
            'Name': 'Credits',
            'MarkerType': 'CreditsStart',
          },
        ],
      });
      expect(item.chapters, hasLength(2));
      expect(item.chapters.first.startMs, 1000);
      expect(item.chapters.first.markerType, 'IntroStart');
      expect(item.chapters.last.startMs, 90000);
    });

    test('缺省 Chapters → 空列表', () {
      final item =
          MediaItem.fromJson({'Id': 'm1', 'Name': '电影', 'Type': 'Movie'});
      expect(item.chapters, isEmpty);
    });
  });

  group('刮削字段挖掘（698 ①）', () {
    test('CriticRating 解析（烂番茄影评分 0–100）', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '电影',
        'Type': 'Movie',
        'CriticRating': 88.0,
      });
      expect(item.criticRating, 88.0);
    });

    test('CustomRating 原样保存 + doubanRating 多形态解析', () {
      Map<String, dynamic> json(String custom) => {
            'Id': 'm1',
            'Name': '电影',
            'Type': 'Movie',
            'CustomRating': custom,
          };
      // 常见形态：豆瓣刮削插件写「豆瓣 8.9」/「8.9」/「8.9/10」。
      expect(MediaItem.fromJson(json('豆瓣 8.9')).doubanRating, 8.9);
      expect(MediaItem.fromJson(json('8.9')).doubanRating, 8.9);
      expect(MediaItem.fromJson(json('8.9/10')).doubanRating, 8.9);
      // 原样保留。
      expect(MediaItem.fromJson(json('豆瓣 8.9')).customRating, '豆瓣 8.9');
    });

    test('doubanRating 脏数据防御（超范围/无数值/缺失 → null）', () {
      Map<String, dynamic> json([Object? custom]) => {
            'Id': 'm1',
            'Name': '电影',
            'Type': 'Movie',
            if (custom != null) 'CustomRating': custom,
          };
      expect(MediaItem.fromJson(json('18.9')).doubanRating, isNull);
      expect(MediaItem.fromJson(json('豆瓣')).doubanRating, isNull);
      expect(MediaItem.fromJson(json()).doubanRating, isNull);
    });

    test('doubanId 从 ProviderIds.Douban 取（忽略大小写）', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '电影',
        'Type': 'Movie',
        'ProviderIds': {'Douban': '3541415'},
      });
      expect(item.doubanId, '3541415');
      expect(MediaItem.fromJson({'Id': 'm1', 'Name': 'x', 'Type': 'Movie'}).doubanId, isNull);
    });

    test('703e T4：playedPercentage 缺字段时用 进度/时长 自算兜底', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '电影',
        'Type': 'Movie',
        'RunTimeTicks': 100000000, // 10s
        'UserData': {'PlaybackPositionTicks': 50000000}, // 5s → 50%
      });
      expect(item.playedPercentage, moreOrLessEquals(50, epsilon: 0.1));

      // 服务端给了 PlayedPercentage 时优先用之。
      final direct = MediaItem.fromJson({
        'Id': 'm2',
        'Name': '电影2',
        'Type': 'Movie',
        'RunTimeTicks': 100000000,
        'UserData': {
          'PlaybackPositionTicks': 50000000,
          'PlayedPercentage': 30,
        },
      });
      expect(direct.playedPercentage, 30);
    });

    test('704：时长三源——根级缺失时用 MediaSources[0].RunTimeTicks', () {
      final item = MediaItem.fromJson({
        'Id': 'm3',
        'Name': '电影3',
        'Type': 'Movie',
        'MediaSources': [
          {'RunTimeTicks': 200000000}, // 20s
        ],
        'UserData': {'PlaybackPositionTicks': 50000000}, // 5s → 25%
      });
      expect(item.playedPercentage, moreOrLessEquals(25, epsilon: 0.1));
    });
  });
}
