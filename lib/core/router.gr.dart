// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// AutoRouterGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'package:auto_route/auto_route.dart' as _i21;
import 'package:groovy_box/screens/about.dart' as _i1;
import 'package:groovy_box/screens/albums.dart' as _i2;
import 'package:groovy_box/screens/artists.dart' as _i3;
import 'package:groovy_box/screens/downloads.dart' as _i4;
import 'package:groovy_box/screens/explore.dart' as _i5;
import 'package:groovy_box/screens/friend_profile.dart' as _i7;
import 'package:groovy_box/screens/library.dart' as _i8;
import 'package:groovy_box/screens/media_library.dart' as _i9;
import 'package:groovy_box/screens/owned_playlist.dart' as _i10;
import 'package:groovy_box/screens/player_screen.dart' as _i11;
import 'package:groovy_box/screens/playlists.dart' as _i12;
import 'package:groovy_box/screens/profile.dart' as _i13;
import 'package:groovy_box/screens/pulsar_playlist.dart' as _i14;
import 'package:groovy_box/screens/search.dart' as _i15;
import 'package:groovy_box/screens/settings.dart' as _i16;
import 'package:groovy_box/screens/setup.dart' as _i17;
import 'package:groovy_box/screens/smart_shuffle.dart' as _i19;
import 'package:groovy_box/screens/solink_favourites.dart' as _i20;
import 'package:groovy_box/shell/shell_screen.dart' as _i18;
import 'package:groovy_box/shell/tab_stack.dart' as _i6;
import 'package:material_ui/material_ui.dart' as _i22;

/// generated route for
/// [_i1.AboutScreen]
class AboutRoute extends _i21.PageRouteInfo<void> {
  const AboutRoute({List<_i21.PageRouteInfo>? children})
    : super(AboutRoute.name, initialChildren: children);

  static const String name = 'AboutRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i1.AboutScreen();
    },
  );
}

/// generated route for
/// [_i2.AlbumDetailScreen]
class AlbumDetailRoute extends _i21.PageRouteInfo<AlbumDetailRouteArgs> {
  AlbumDetailRoute({
    _i22.Key? key,
    required String sourceId,
    required String albumId,
    String? albumName,
    List<_i21.PageRouteInfo>? children,
  }) : super(
         AlbumDetailRoute.name,
         args: AlbumDetailRouteArgs(
           key: key,
           sourceId: sourceId,
           albumId: albumId,
           albumName: albumName,
         ),
         rawPathParams: {'sourceId': sourceId, 'albumId': albumId},
         initialChildren: children,
       );

  static const String name = 'AlbumDetailRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<AlbumDetailRouteArgs>(
        orElse: () => AlbumDetailRouteArgs(
          sourceId: pathParams.getString('sourceId'),
          albumId: pathParams.getString('albumId'),
        ),
      );
      return _i2.AlbumDetailScreen(
        key: args.key,
        sourceId: args.sourceId,
        albumId: args.albumId,
        albumName: args.albumName,
      );
    },
  );
}

class AlbumDetailRouteArgs {
  const AlbumDetailRouteArgs({
    this.key,
    required this.sourceId,
    required this.albumId,
    this.albumName,
  });

  final _i22.Key? key;

  final String sourceId;

  final String albumId;

  final String? albumName;

  @override
  String toString() {
    return 'AlbumDetailRouteArgs{key: $key, sourceId: $sourceId, albumId: $albumId, albumName: $albumName}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AlbumDetailRouteArgs) return false;
    return key == other.key &&
        sourceId == other.sourceId &&
        albumId == other.albumId &&
        albumName == other.albumName;
  }

  @override
  int get hashCode =>
      key.hashCode ^ sourceId.hashCode ^ albumId.hashCode ^ albumName.hashCode;
}

/// generated route for
/// [_i3.ArtistDetailScreen]
class ArtistDetailRoute extends _i21.PageRouteInfo<ArtistDetailRouteArgs> {
  ArtistDetailRoute({
    _i22.Key? key,
    required String sourceId,
    required String artistId,
    String? artistName,
    List<_i21.PageRouteInfo>? children,
  }) : super(
         ArtistDetailRoute.name,
         args: ArtistDetailRouteArgs(
           key: key,
           sourceId: sourceId,
           artistId: artistId,
           artistName: artistName,
         ),
         rawPathParams: {'sourceId': sourceId, 'artistId': artistId},
         initialChildren: children,
       );

  static const String name = 'ArtistDetailRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<ArtistDetailRouteArgs>(
        orElse: () => ArtistDetailRouteArgs(
          sourceId: pathParams.getString('sourceId'),
          artistId: pathParams.getString('artistId'),
        ),
      );
      return _i3.ArtistDetailScreen(
        key: args.key,
        sourceId: args.sourceId,
        artistId: args.artistId,
        artistName: args.artistName,
      );
    },
  );
}

class ArtistDetailRouteArgs {
  const ArtistDetailRouteArgs({
    this.key,
    required this.sourceId,
    required this.artistId,
    this.artistName,
  });

  final _i22.Key? key;

  final String sourceId;

  final String artistId;

  final String? artistName;

  @override
  String toString() {
    return 'ArtistDetailRouteArgs{key: $key, sourceId: $sourceId, artistId: $artistId, artistName: $artistName}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ArtistDetailRouteArgs) return false;
    return key == other.key &&
        sourceId == other.sourceId &&
        artistId == other.artistId &&
        artistName == other.artistName;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      sourceId.hashCode ^
      artistId.hashCode ^
      artistName.hashCode;
}

/// generated route for
/// [_i4.DownloadsScreen]
class DownloadsRoute extends _i21.PageRouteInfo<void> {
  const DownloadsRoute({List<_i21.PageRouteInfo>? children})
    : super(DownloadsRoute.name, initialChildren: children);

  static const String name = 'DownloadsRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i4.DownloadsScreen();
    },
  );
}

/// generated route for
/// [_i5.ExploreScreen]
class ExploreRoute extends _i21.PageRouteInfo<void> {
  const ExploreRoute({List<_i21.PageRouteInfo>? children})
    : super(ExploreRoute.name, initialChildren: children);

  static const String name = 'ExploreRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i5.ExploreScreen();
    },
  );
}

/// generated route for
/// [_i6.ExploreTab]
class ExploreTab extends _i21.PageRouteInfo<void> {
  const ExploreTab({List<_i21.PageRouteInfo>? children})
    : super(ExploreTab.name, initialChildren: children);

  static const String name = 'ExploreTab';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i6.ExploreTab();
    },
  );
}

/// generated route for
/// [_i7.FriendProfileScreen]
class FriendProfileRoute extends _i21.PageRouteInfo<FriendProfileRouteArgs> {
  FriendProfileRoute({
    _i22.Key? key,
    required String accountId,
    String? displayName,
    String? handle,
    String? avatarUrl,
    List<_i21.PageRouteInfo>? children,
  }) : super(
         FriendProfileRoute.name,
         args: FriendProfileRouteArgs(
           key: key,
           accountId: accountId,
           displayName: displayName,
           handle: handle,
           avatarUrl: avatarUrl,
         ),
         rawPathParams: {'accountId': accountId},
         initialChildren: children,
       );

  static const String name = 'FriendProfileRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<FriendProfileRouteArgs>(
        orElse: () => FriendProfileRouteArgs(
          accountId: pathParams.getString('accountId'),
        ),
      );
      return _i7.FriendProfileScreen(
        key: args.key,
        accountId: args.accountId,
        displayName: args.displayName,
        handle: args.handle,
        avatarUrl: args.avatarUrl,
      );
    },
  );
}

class FriendProfileRouteArgs {
  const FriendProfileRouteArgs({
    this.key,
    required this.accountId,
    this.displayName,
    this.handle,
    this.avatarUrl,
  });

  final _i22.Key? key;

  final String accountId;

  final String? displayName;

  final String? handle;

  final String? avatarUrl;

  @override
  String toString() {
    return 'FriendProfileRouteArgs{key: $key, accountId: $accountId, displayName: $displayName, handle: $handle, avatarUrl: $avatarUrl}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FriendProfileRouteArgs) return false;
    return key == other.key &&
        accountId == other.accountId &&
        displayName == other.displayName &&
        handle == other.handle &&
        avatarUrl == other.avatarUrl;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      accountId.hashCode ^
      displayName.hashCode ^
      handle.hashCode ^
      avatarUrl.hashCode;
}

/// generated route for
/// [_i8.LibraryScreen]
class LibraryRoute extends _i21.PageRouteInfo<void> {
  const LibraryRoute({List<_i21.PageRouteInfo>? children})
    : super(LibraryRoute.name, initialChildren: children);

  static const String name = 'LibraryRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i8.LibraryScreen();
    },
  );
}

/// generated route for
/// [_i6.LibraryTab]
class LibraryTab extends _i21.PageRouteInfo<void> {
  const LibraryTab({List<_i21.PageRouteInfo>? children})
    : super(LibraryTab.name, initialChildren: children);

  static const String name = 'LibraryTab';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i6.LibraryTab();
    },
  );
}

/// generated route for
/// [_i9.MediaLibraryScreen]
class MediaLibraryRoute extends _i21.PageRouteInfo<MediaLibraryRouteArgs> {
  MediaLibraryRoute({
    _i22.Key? key,
    required String sourceId,
    List<_i21.PageRouteInfo>? children,
  }) : super(
         MediaLibraryRoute.name,
         args: MediaLibraryRouteArgs(key: key, sourceId: sourceId),
         initialChildren: children,
       );

  static const String name = 'MediaLibraryRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<MediaLibraryRouteArgs>();
      return _i9.MediaLibraryScreen(key: args.key, sourceId: args.sourceId);
    },
  );
}

class MediaLibraryRouteArgs {
  const MediaLibraryRouteArgs({this.key, required this.sourceId});

  final _i22.Key? key;

  final String sourceId;

  @override
  String toString() {
    return 'MediaLibraryRouteArgs{key: $key, sourceId: $sourceId}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MediaLibraryRouteArgs) return false;
    return key == other.key && sourceId == other.sourceId;
  }

  @override
  int get hashCode => key.hashCode ^ sourceId.hashCode;
}

/// generated route for
/// [_i10.OwnedPlaylistDetailScreen]
class OwnedPlaylistDetailRoute
    extends _i21.PageRouteInfo<OwnedPlaylistDetailRouteArgs> {
  OwnedPlaylistDetailRoute({
    _i22.Key? key,
    required int playlistId,
    String? playlistName,
    List<_i21.PageRouteInfo>? children,
  }) : super(
         OwnedPlaylistDetailRoute.name,
         args: OwnedPlaylistDetailRouteArgs(
           key: key,
           playlistId: playlistId,
           playlistName: playlistName,
         ),
         rawPathParams: {'playlistId': playlistId},
         initialChildren: children,
       );

  static const String name = 'OwnedPlaylistDetailRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<OwnedPlaylistDetailRouteArgs>(
        orElse: () => OwnedPlaylistDetailRouteArgs(
          playlistId: pathParams.getInt('playlistId'),
        ),
      );
      return _i10.OwnedPlaylistDetailScreen(
        key: args.key,
        playlistId: args.playlistId,
        playlistName: args.playlistName,
      );
    },
  );
}

class OwnedPlaylistDetailRouteArgs {
  const OwnedPlaylistDetailRouteArgs({
    this.key,
    required this.playlistId,
    this.playlistName,
  });

  final _i22.Key? key;

  final int playlistId;

  final String? playlistName;

  @override
  String toString() {
    return 'OwnedPlaylistDetailRouteArgs{key: $key, playlistId: $playlistId, playlistName: $playlistName}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! OwnedPlaylistDetailRouteArgs) return false;
    return key == other.key &&
        playlistId == other.playlistId &&
        playlistName == other.playlistName;
  }

  @override
  int get hashCode =>
      key.hashCode ^ playlistId.hashCode ^ playlistName.hashCode;
}

/// generated route for
/// [_i11.PlayerScreen]
class PlayerRoute extends _i21.PageRouteInfo<void> {
  const PlayerRoute({List<_i21.PageRouteInfo>? children})
    : super(PlayerRoute.name, initialChildren: children);

  static const String name = 'PlayerRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i11.PlayerScreen();
    },
  );
}

/// generated route for
/// [_i12.PlaylistDetailScreen]
class PlaylistDetailRoute extends _i21.PageRouteInfo<PlaylistDetailRouteArgs> {
  PlaylistDetailRoute({
    _i22.Key? key,
    required String sourceId,
    required String playlistId,
    String? playlistName,
    List<_i21.PageRouteInfo>? children,
  }) : super(
         PlaylistDetailRoute.name,
         args: PlaylistDetailRouteArgs(
           key: key,
           sourceId: sourceId,
           playlistId: playlistId,
           playlistName: playlistName,
         ),
         rawPathParams: {'sourceId': sourceId, 'playlistId': playlistId},
         initialChildren: children,
       );

  static const String name = 'PlaylistDetailRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<PlaylistDetailRouteArgs>(
        orElse: () => PlaylistDetailRouteArgs(
          sourceId: pathParams.getString('sourceId'),
          playlistId: pathParams.getString('playlistId'),
        ),
      );
      return _i12.PlaylistDetailScreen(
        key: args.key,
        sourceId: args.sourceId,
        playlistId: args.playlistId,
        playlistName: args.playlistName,
      );
    },
  );
}

class PlaylistDetailRouteArgs {
  const PlaylistDetailRouteArgs({
    this.key,
    required this.sourceId,
    required this.playlistId,
    this.playlistName,
  });

  final _i22.Key? key;

  final String sourceId;

  final String playlistId;

  final String? playlistName;

  @override
  String toString() {
    return 'PlaylistDetailRouteArgs{key: $key, sourceId: $sourceId, playlistId: $playlistId, playlistName: $playlistName}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PlaylistDetailRouteArgs) return false;
    return key == other.key &&
        sourceId == other.sourceId &&
        playlistId == other.playlistId &&
        playlistName == other.playlistName;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      sourceId.hashCode ^
      playlistId.hashCode ^
      playlistName.hashCode;
}

/// generated route for
/// [_i13.ProfileScreen]
class ProfileRoute extends _i21.PageRouteInfo<void> {
  const ProfileRoute({List<_i21.PageRouteInfo>? children})
    : super(ProfileRoute.name, initialChildren: children);

  static const String name = 'ProfileRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i13.ProfileScreen();
    },
  );
}

/// generated route for
/// [_i6.ProfileTab]
class ProfileTab extends _i21.PageRouteInfo<void> {
  const ProfileTab({List<_i21.PageRouteInfo>? children})
    : super(ProfileTab.name, initialChildren: children);

  static const String name = 'ProfileTab';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i6.ProfileTab();
    },
  );
}

/// generated route for
/// [_i14.PulsarPlaylistDetailScreen]
class PulsarPlaylistDetailRoute
    extends _i21.PageRouteInfo<PulsarPlaylistDetailRouteArgs> {
  PulsarPlaylistDetailRoute({
    _i22.Key? key,
    required String playlistId,
    String? playlistName,
    String? ownerName,
    List<_i21.PageRouteInfo>? children,
  }) : super(
         PulsarPlaylistDetailRoute.name,
         args: PulsarPlaylistDetailRouteArgs(
           key: key,
           playlistId: playlistId,
           playlistName: playlistName,
           ownerName: ownerName,
         ),
         rawPathParams: {'playlistId': playlistId},
         initialChildren: children,
       );

  static const String name = 'PulsarPlaylistDetailRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<PulsarPlaylistDetailRouteArgs>(
        orElse: () => PulsarPlaylistDetailRouteArgs(
          playlistId: pathParams.getString('playlistId'),
        ),
      );
      return _i14.PulsarPlaylistDetailScreen(
        key: args.key,
        playlistId: args.playlistId,
        playlistName: args.playlistName,
        ownerName: args.ownerName,
      );
    },
  );
}

class PulsarPlaylistDetailRouteArgs {
  const PulsarPlaylistDetailRouteArgs({
    this.key,
    required this.playlistId,
    this.playlistName,
    this.ownerName,
  });

  final _i22.Key? key;

  final String playlistId;

  final String? playlistName;

  final String? ownerName;

  @override
  String toString() {
    return 'PulsarPlaylistDetailRouteArgs{key: $key, playlistId: $playlistId, playlistName: $playlistName, ownerName: $ownerName}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PulsarPlaylistDetailRouteArgs) return false;
    return key == other.key &&
        playlistId == other.playlistId &&
        playlistName == other.playlistName &&
        ownerName == other.ownerName;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      playlistId.hashCode ^
      playlistName.hashCode ^
      ownerName.hashCode;
}

/// generated route for
/// [_i15.SearchScreen]
class SearchRoute extends _i21.PageRouteInfo<void> {
  const SearchRoute({List<_i21.PageRouteInfo>? children})
    : super(SearchRoute.name, initialChildren: children);

  static const String name = 'SearchRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i15.SearchScreen();
    },
  );
}

/// generated route for
/// [_i6.SearchTab]
class SearchTab extends _i21.PageRouteInfo<void> {
  const SearchTab({List<_i21.PageRouteInfo>? children})
    : super(SearchTab.name, initialChildren: children);

  static const String name = 'SearchTab';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i6.SearchTab();
    },
  );
}

/// generated route for
/// [_i16.SettingsScreen]
class SettingsRoute extends _i21.PageRouteInfo<void> {
  const SettingsRoute({List<_i21.PageRouteInfo>? children})
    : super(SettingsRoute.name, initialChildren: children);

  static const String name = 'SettingsRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i16.SettingsScreen();
    },
  );
}

/// generated route for
/// [_i6.SettingsTab]
class SettingsTab extends _i21.PageRouteInfo<void> {
  const SettingsTab({List<_i21.PageRouteInfo>? children})
    : super(SettingsTab.name, initialChildren: children);

  static const String name = 'SettingsTab';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i6.SettingsTab();
    },
  );
}

/// generated route for
/// [_i17.SetupScreen]
class SetupRoute extends _i21.PageRouteInfo<void> {
  const SetupRoute({List<_i21.PageRouteInfo>? children})
    : super(SetupRoute.name, initialChildren: children);

  static const String name = 'SetupRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i17.SetupScreen();
    },
  );
}

/// generated route for
/// [_i18.ShellScreen]
class ShellRoute extends _i21.PageRouteInfo<void> {
  const ShellRoute({List<_i21.PageRouteInfo>? children})
    : super(ShellRoute.name, initialChildren: children);

  static const String name = 'ShellRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i18.ShellScreen();
    },
  );
}

/// generated route for
/// [_i19.SmartShuffleScreen]
class SmartShuffleRoute extends _i21.PageRouteInfo<void> {
  const SmartShuffleRoute({List<_i21.PageRouteInfo>? children})
    : super(SmartShuffleRoute.name, initialChildren: children);

  static const String name = 'SmartShuffleRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i19.SmartShuffleScreen();
    },
  );
}

/// generated route for
/// [_i20.SolinkFavouritesScreen]
class SolinkFavouritesRoute extends _i21.PageRouteInfo<void> {
  const SolinkFavouritesRoute({List<_i21.PageRouteInfo>? children})
    : super(SolinkFavouritesRoute.name, initialChildren: children);

  static const String name = 'SolinkFavouritesRoute';

  static _i21.PageInfo page = _i21.PageInfo(
    name,
    builder: (data) {
      return const _i20.SolinkFavouritesScreen();
    },
  );
}
