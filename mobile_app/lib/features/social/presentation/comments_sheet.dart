import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/theme/app_colors.dart';
import '../data/social_repository.dart';
import 'post_card.dart';

Future<void> showPostComments(
  BuildContext context,
  SocialRepository repository,
  SocialPost post, {
  VoidCallback? onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.48),
    builder: (_) => _PostCommentsSheet(
      repository: repository,
      post: post,
      onChanged: onChanged,
    ),
  );
}

class _PostCommentsSheet extends StatefulWidget {
  final SocialRepository repository;
  final SocialPost post;
  final VoidCallback? onChanged;

  const _PostCommentsSheet({
    required this.repository,
    required this.post,
    this.onChanged,
  });

  @override
  State<_PostCommentsSheet> createState() => _PostCommentsSheetState();
}

class _PostCommentsSheetState extends State<_PostCommentsSheet> {
  final _controller = TextEditingController();
  final _composerFocus = FocusNode();
  late Future<List<Map<String, dynamic>>> _comments;
  String? _replyCommentId;
  String? _replyAuthor;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _comments = widget.repository.getComments(widget.post.id);
  }

  @override
  void dispose() {
    _controller.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  void _retryComments() {
    setState(() => _comments = widget.repository.getComments(widget.post.id));
  }

  void _startReply(Map<String, dynamic> comment) {
    final id = comment['id'];
    if (id is! String || id.isEmpty) return;
    final authorData = comment['author'];
    final author = authorData is Map ? authorData['name'] : null;
    setState(() {
      _replyCommentId = id;
      _replyAuthor = author is String && author.trim().isNotEmpty
          ? author.trim()
          : 'this creator';
    });
    FocusScope.of(context).requestFocus(_composerFocus);
  }

  Future<void> _sendComment() async {
    final body = _controller.text.trim();
    if (_sending || body.isEmpty) return;
    setState(() => _sending = true);
    try {
      await widget.repository.addComment(
        widget.post.id,
        body,
        parentCommentId: _replyCommentId,
      );
      if (!mounted) return;
      _controller.clear();
      setState(() {
        _replyCommentId = null;
        _replyAuthor = null;
        _comments = widget.repository.getComments(widget.post.id);
      });
      widget.onChanged?.call();
    } on DioException catch (error) {
      if (mounted) _showMessage(DioClient.parseError(error));
    } catch (_) {
      if (mounted) {
        _showMessage('Could not send the comment. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _reportComment(Map<String, dynamic> comment) async {
    final id = comment['id'];
    if (id is! String || id.isEmpty) return;
    final reason = await showPostReportDialog(
      context,
      contentType: 'comment',
    );
    if (!mounted || reason == null) return;
    try {
      await widget.repository.reportComment(id, reason);
      if (mounted) _showMessage('Comment reported for review.');
    } on DioException catch (error) {
      if (mounted) _showMessage(DioClient.parseError(error));
    } catch (_) {
      if (mounted) _showMessage('Could not report this comment. Try again.');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final foreground =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final secondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final media = MediaQuery.of(context);
    final keyboardInset = media.viewInsets.bottom;
    final availableHeight = math.max(0.0, media.size.height - keyboardInset);
    final panelHeight = math.min(media.size.height * 0.88, availableHeight);

    return AnimatedPadding(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: SizedBox(
        height: panelHeight,
        child: Material(
          color: surface,
          elevation: 16,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Column(
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: secondary.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          gradient: isDark
                              ? AppColors.primaryGradientDark
                              : AppColors.primaryGradientLight,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.forum_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Discussion',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: foreground,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                            Text(
                              'Share a thought. Keep it constructive.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close discussion',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(Icons.close_rounded, color: secondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: secondary.withValues(alpha: 0.16)),
                  Expanded(
                    child: FutureBuilder<List<Map<String, dynamic>>>(
                      future: _comments,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return Center(
                            child: CircularProgressIndicator(
                              color: isDark
                                  ? AppColors.primary
                                  : AppColors.primaryLight,
                              strokeWidth: 2.5,
                            ),
                          );
                        }
                        if (snapshot.hasError) {
                          return _CommentsState(
                            icon: Icons.cloud_off_rounded,
                            title: 'Comments did not load',
                            message: 'Check your connection and try again.',
                            action: 'Retry',
                            onAction: _retryComments,
                            foreground: foreground,
                            secondary: secondary,
                          );
                        }
                        final comments = snapshot.data ?? const [];
                        if (comments.isEmpty) {
                          return _CommentsState(
                            icon: Icons.chat_bubble_outline_rounded,
                            title: 'Start the conversation',
                            message:
                                'Ask a question or add useful context to this post.',
                            foreground: foreground,
                            secondary: secondary,
                          );
                        }
                        return ListView.separated(
                          padding: const EdgeInsets.only(top: 12, bottom: 14),
                          itemCount: comments.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final comment = comments[index];
                            return _CommentTile(
                              key: ValueKey(comment['id'] ?? index),
                              comment: comment,
                              secondary: secondary,
                              onReply: () => _startReply(comment),
                              onReport: () => _reportComment(comment),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: _replyAuthor == null
                        ? const SizedBox.shrink(key: ValueKey('no-reply'))
                        : Container(
                            key: const ValueKey('replying'),
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.only(left: 12),
                            decoration: BoxDecoration(
                              color: (isDark
                                      ? AppColors.primary
                                      : AppColors.primaryLight)
                                  .withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.reply_rounded,
                                  size: 17,
                                  color: isDark
                                      ? AppColors.primary
                                      : AppColors.primaryLight,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    'Replying to $_replyAuthor',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: foreground,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Cancel reply',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => setState(() {
                                    _replyCommentId = null;
                                    _replyAuthor = null;
                                  }),
                                  icon: Icon(Icons.close_rounded,
                                      size: 17, color: secondary),
                                ),
                              ],
                            ),
                          ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _composerFocus,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 2000,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.newline,
                          decoration: InputDecoration(
                            hintText: _replyAuthor == null
                                ? 'Write a comment…'
                                : 'Write a reply…',
                            counterText: '',
                            filled: true,
                            fillColor: isDark
                                ? AppColors.cardDark
                                : AppColors.backgroundLight,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 15, vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide(
                                color: secondary.withValues(alpha: 0.12),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide(
                                color: isDark
                                    ? AppColors.primary
                                    : AppColors.primaryLight,
                                width: 1.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: FilledButton(
                          onPressed: _sending ? null : _sendComment,
                          style: FilledButton.styleFrom(
                            padding: EdgeInsets.zero,
                            backgroundColor: isDark
                                ? AppColors.primary
                                : AppColors.primaryLight,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: _sending
                              ? const SizedBox(
                                  width: 19,
                                  height: 19,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.arrow_upward_rounded),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommentsState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;
  final Color foreground;
  final Color secondary;

  const _CommentsState({
    required this.icon,
    required this.title,
    required this.message,
    required this.foreground,
    required this.secondary,
    this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: secondary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(19),
                ),
                child: Icon(icon, color: secondary, size: 25),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: secondary, height: 1.4, fontSize: 12),
              ),
              if (action != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: Text(action!),
                ),
              ],
            ],
          ),
        ),
      );
}

class _CommentTile extends StatelessWidget {
  final Map<String, dynamic> comment;
  final Color secondary;
  final VoidCallback onReply;
  final VoidCallback onReport;

  const _CommentTile({
    super.key,
    required this.comment,
    required this.secondary,
    required this.onReply,
    required this.onReport,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final authorData = comment['author'];
    final author = authorData is Map ? authorData['name'] : null;
    final name =
        author is String && author.trim().isNotEmpty ? author.trim() : 'User';
    final body = comment['body'] is String ? comment['body'] as String : '';
    final replyTarget = comment['reply_to'];
    final isReply = comment['parent_comment_id'] is String;
    final timestamp = _commentTime(comment['created_at']);
    final background = isDark ? AppColors.cardDark : AppColors.cardLight;
    final initial = name.characters.first.toUpperCase();

    return Container(
      padding: EdgeInsets.fromLTRB(isReply ? 10 : 12, 11, 7, 11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: secondary.withValues(alpha: isDark ? 0.13 : 0.1),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isReply)
            Container(
              width: 2,
              height: 34,
              margin: const EdgeInsets.only(right: 9, top: 1),
              decoration: BoxDecoration(
                color: AppColors.primaryLight.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          CircleAvatar(
            radius: 17,
            backgroundColor:
                (isDark ? AppColors.primary : AppColors.primaryLight)
                    .withValues(alpha: 0.13),
            child: Text(
              initial,
              style: TextStyle(
                color: isDark ? AppColors.primary : AppColors.primaryLight,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (isReply && replyTarget is String) ...[
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          '↗ $replyTarget',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: secondary, fontSize: 11),
                        ),
                      ),
                    ],
                    if (timestamp.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Text('· $timestamp',
                          style: TextStyle(color: secondary, fontSize: 10)),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  body,
                  style: TextStyle(
                    color: foreground.withValues(alpha: 0.9),
                    height: 1.38,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 144),
            tooltip: 'Comment actions',
            onSelected: (value) {
              if (value == 'reply') onReply();
              if (value == 'report') onReport();
            },
            itemBuilder: (_) => [
              if (!isReply)
                const PopupMenuItem(
                  value: 'reply',
                  child: Row(
                    children: [
                      Icon(Icons.reply_rounded, size: 19),
                      SizedBox(width: 12),
                      Text('Reply'),
                    ],
                  ),
                ),
              const PopupMenuItem(
                value: 'report',
                child: Row(
                  children: [
                    Icon(Icons.flag_outlined, size: 18),
                    SizedBox(width: 12),
                    Text('Report'),
                  ],
                ),
              ),
            ],
            icon: Icon(Icons.more_horiz_rounded, color: secondary, size: 20),
          ),
        ],
      ),
    );
  }
}

String _commentTime(Object? rawValue) {
  if (rawValue is! String) return '';
  final createdAt = DateTime.tryParse(rawValue)?.toLocal();
  if (createdAt == null) return '';
  final age = DateTime.now().difference(createdAt);
  if (age.isNegative || age.inMinutes < 1) return 'now';
  if (age.inHours < 1) return '${age.inMinutes}m';
  if (age.inDays < 1) return '${age.inHours}h';
  if (age.inDays < 7) return '${age.inDays}d';
  return '${createdAt.day}/${createdAt.month}';
}
