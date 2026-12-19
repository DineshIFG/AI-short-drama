import 'package:equatable/equatable.dart';

/// Everything needed to post one episode: per-platform text and two thumbnails.
class PublishKit extends Equatable {
  final String youtubeTitle;
  final String youtubeDescription;
  final List<String> youtubeTags;
  final String tiktokCaption;
  final String facebookCaption;
  final String instagramCaption;
  final String pinnedComment;
  final String hookText;
  final String? coverUrl; // 1080x1920
  final String? thumbnailUrl; // 1280x720
  final DateTime? createdAt;

  const PublishKit({
    required this.youtubeTitle,
    required this.youtubeDescription,
    required this.youtubeTags,
    required this.tiktokCaption,
    required this.facebookCaption,
    required this.instagramCaption,
    required this.pinnedComment,
    required this.hookText,
    this.coverUrl,
    this.thumbnailUrl,
    this.createdAt,
  });

  @override
  List<Object?> get props => [youtubeTitle, youtubeDescription, youtubeTags, tiktokCaption, facebookCaption, instagramCaption,
        pinnedComment, hookText, coverUrl, thumbnailUrl, createdAt];
}
