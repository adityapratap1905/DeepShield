import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:video_player/video_player.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/widgets/ds_aurora_background.dart';
import '../../../core/widgets/ds_button.dart';
import '../../../core/widgets/ds_card.dart';
import '../../../models/scan_result_model.dart';
import '../../social/data/social_repository.dart';
import '../../../routes/app_router.dart';
import 'model_feedback_card.dart';

/// Displays the estimate returned by the configured analysis service.
class ScanResultScreen extends StatelessWidget {
  final ScanResultModel result;
  const ScanResultScreen({super.key, required this.result});

  Future<void> _shareReport(BuildContext context) async {
    try {
      await SocialRepository().shareScanReport(result);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Scan report shared to the community feed.')),
      );
    } on DioException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(DioClient.parseError(error))),
      );
    } on Exception catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  bool get _isVideoScan => result.scanType == ScanType.video;
  bool get _isPhotoScan => result.scanType == ScanType.file;
  bool get _isUrlScan => result.scanType == ScanType.url;
  bool get _qualityLimited {
    final quality = result.extraData?['quality_assessment'];
    return quality is Map && quality['status'] == 'warning';
  }

  String get _urlThreatTypes {
    final types = result.extraData?['threat_types'];
    return types is List && types.isNotEmpty
        ? types.join(', ')
        : 'No threat-list match returned';
  }

  bool get _isSafe =>
      !_isVideoScan &&
      !result.isDemo &&
      (_aiAssessment == 'no_strong_signal' ||
          (_aiAssessment == null &&
              _aiPrediction == 'no_ai_generation_signal')) &&
      _faceAssessment == 'no_face_manipulation_signal';

  String? get _aiPrediction => result.extraData?['prediction'] as String?;
  String? get _aiAssessment =>
      result.extraData?['ai_generation_assessment'] as String?;
  String get _aiCheckStatus {
    if (_aiAssessment == 'inconclusive') {
      return 'AI-generation check inconclusive';
    }
    if (_aiAssessment == 'signal_detected') {
      return 'AI-generation signal found';
    }
    if (_aiAssessment == 'no_strong_signal') {
      return 'No strong AI-generation signal';
    }
    return switch (_aiPrediction) {
      'ai_generated' => 'AI-generation signal found',
      'no_ai_generation_signal' => 'No strong AI-generation signal',
      _ => 'AI-generation check unavailable',
    };
  }

  String? get _facePrediction =>
      result.extraData?['face_manipulation_prediction'] as String?;
  String? get _faceAssessment =>
      (result.extraData?['face_manipulation_assessment'] as String?) ??
      _facePrediction;
  double? get _faceManipulationScore =>
      (result.extraData?['face_manipulation_probability'] as num?)?.toDouble();
  int get _facesDetected =>
      (result.extraData?['faces_detected'] as num?)?.toInt() ?? 0;
  int get _facesAnalyzed =>
      (result.extraData?['faces_analyzed'] as num?)?.toInt() ?? 0;

  String get _faceCheckStatus {
    if (_qualityLimited && _facesAnalyzed > 0) {
      return 'Image quality flagged — face check inconclusive';
    }
    return switch (_faceAssessment) {
      'face_manipulation_signal' => 'Face manipulation signal found',
      'face_manipulation_inconclusive' =>
        'Borderline score — face check inconclusive',
      'no_face_manipulation_signal' =>
        'No strong signal in analyzed face crops',
      'no_face_detected' => 'Not run — no face detected',
      _ => 'Face check unavailable',
    };
  }

  bool get _hasManipulationSignal =>
      (_aiAssessment == 'signal_detected' ||
          (_aiAssessment == null && _aiPrediction == 'ai_generated')) ||
      _faceAssessment == 'face_manipulation_signal' ||
      (_isVideoScan &&
          (result.extraData?['assessment'] == 'likely_manipulated' ||
              (result.extraData?['assessment'] == null &&
                  result.extraData?['prediction'] == 'FAKE')));

  Color _getPrimaryColor(bool isDark) {
    if (_isUrlScan) {
      return result.extraData?['verdict'] == 'listed_threat'
          ? (isDark ? AppColors.danger : AppColors.dangerLight)
          : (isDark
              ? AppColors.textSecondaryDark
              : AppColors.textSecondaryLight);
    }
    if (_hasManipulationSignal) {
      return isDark ? AppColors.danger : AppColors.dangerLight;
    }
    if (_isSafe) return isDark ? AppColors.success : AppColors.successLight;
    return isDark ? AppColors.warning : AppColors.warningLight;
  }

  IconData get _icon => _hasManipulationSignal
      ? Icons.gpp_bad_rounded
      : _isVideoScan
          ? Icons.movie_filter_rounded
          : _isUrlScan
              ? Icons.shield_outlined
              : Icons.analytics_rounded;
  String get _verdict {
    if (result.isDemo) return 'Demo Only — No Analysis';
    if (_isUrlScan) {
      return result.extraData?['verdict'] == 'listed_threat'
          ? 'Threat List Match'
          : 'No Threat List Match';
    }
    if (_isVideoScan) {
      switch (result.extraData?['assessment']) {
        case 'likely_authentic':
          return 'Likely Authentic — Video Estimate';
        case 'likely_manipulated':
          return 'Likely Manipulated Signal Found';
        case 'inconclusive':
          return 'Video Assessment Inconclusive';
      }
      return result.extraData?['prediction'] == 'FAKE'
          ? 'Video Deepfake Signal Found'
          : 'No Strong Video Deepfake Signal';
    }
    final aiSignal = _aiAssessment == 'signal_detected' ||
        (_aiAssessment == null && _aiPrediction == 'ai_generated');
    final faceSignal = _faceAssessment == 'face_manipulation_signal';
    if (aiSignal && faceSignal) return 'Multiple Manipulation Signals Found';
    if (faceSignal) return 'Face Manipulation Signal Found';
    if (aiSignal) return 'AI-Generated Signal Found';
    if (_faceAssessment == 'no_face_detected' ||
        _faceAssessment == 'face_manipulation_inconclusive') {
      return 'Face Check Inconclusive';
    }
    if (_facesAnalyzed > 0) return 'No Strong Manipulation Signal Found';
    return 'No Strong AI-Generation Signal';
  }

  String get _description {
    if (result.isDemo) {
      return 'No model analysis was performed, so this result says nothing about the image.';
    }
    if (_isUrlScan) {
      return result.extraData?['explanation'] as String? ??
          'A missing threat-list match is not proof that the website is safe.';
    }
    if (_isVideoScan) {
      if (result.extraData?['assessment'] == 'inconclusive') {
        return 'The score falls in the validation-selected review band. This estimate is not proof of authenticity or manipulation.';
      }
      return 'A few frames were sampled from this clip. This estimate is not proof of authenticity.';
    }
    if (_qualityLimited) {
      return 'Image quality flags make the photo assessment inconclusive. Upload a clearer image if possible. Model estimates are not proof of authenticity.';
    }
    if (_faceAssessment == 'no_face_detected') {
      return 'No face was detected, so face manipulation could not be assessed. Model estimates are not proof of authenticity.';
    }
    if (_faceAssessment == 'face_manipulation_inconclusive') {
      return 'The face score was close to the model decision threshold, so this check is inconclusive. Model estimates are not proof of authenticity.';
    }
    if (_aiAssessment == 'inconclusive') {
      return 'Image quality flags make the AI-generation check inconclusive. Upload a clearer image if possible. Model estimates are not proof of authenticity.';
    }
    return 'These model scores are estimates, not proof. The face check only evaluates detected face crops.';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = _getPrimaryColor(isDark);
    final background =
        isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;

    return Scaffold(
      backgroundColor: background,
      body: DSAuroraBackground(
        subtle: true,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            // ── Sticky result header ─────────────────────────────────
            SliverAppBar(
              pinned: true,
              backgroundColor: background,
              title: Text('Scan Result',
                  style: TextStyle(
                      color: textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700)),
              leading: IconButton(
                icon: Icon(Icons.arrow_back_rounded, color: textPrimary),
                onPressed: () => context.pop(),
              ),
            ),

            // ── Detail cards ─────────────────────────────────────────
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  const SizedBox(height: 20),
                  if (result.sourceMediaPath != null)
                    _LocalMediaPreview(
                      path: result.sourceMediaPath!,
                      isVideo: _isVideoScan,
                    ),
                  if (result.sourceMediaPath != null)
                    const SizedBox(height: 16),

                  _ResultHero(
                    primaryColor: primaryColor,
                    icon: _icon,
                    verdict: _verdict,
                    description: _description,
                    confidenceScore: result.isDemo || _isUrlScan
                        ? null
                        : result.confidenceScore,
                    isVideoScan: _isVideoScan,
                  ),
                  const SizedBox(height: 14),

                  // Show the separate AI-generation and face-analysis outputs.
                  if (result.isDemo)
                    const _DemoResultNotice()
                  else if (_isUrlScan)
                    _UrlReputationCard(
                      result: result,
                      isDark: isDark,
                      primaryColor: primaryColor,
                    )
                  else if (_isVideoScan)
                    _VideoAnalysisCard(
                      result: result,
                      isDark: isDark,
                      primaryColor: primaryColor,
                    )
                  else
                    _ModelScoreCard(
                      score: result.confidenceScore,
                      aiCheckStatus: _aiCheckStatus,
                      faceScore: _faceManipulationScore,
                      faceCheckStatus: _faceCheckStatus,
                      faceCheckWasSkipped:
                          _facePrediction == 'no_face_detected',
                      facesDetected: _facesDetected,
                      facesAnalyzed: _facesAnalyzed,
                      isDark: isDark,
                      primaryColor: primaryColor,
                    )
                        .animate()
                        .fadeIn(delay: 100.ms)
                        .slideY(begin: 0.2, end: 0, delay: 100.ms),

                  const SizedBox(height: 16),

                  if (!result.isDemo && _isVideoScan)
                    _VideoGuidanceCard(isDark: isDark)
                  else if (!result.isDemo && _isPhotoScan)
                    _ResultGuidanceCard(
                      faceCheckWasSkipped:
                          _facePrediction == 'no_face_detected',
                      isDark: isDark,
                    ),

                  if (!result.isDemo && _isPhotoScan) ...[
                    const SizedBox(height: 12),
                    ModelFeedbackCard(result: result),
                  ],

                  if (!result.isDemo) const SizedBox(height: 16),

                  if (!result.isDemo && !_isUrlScan && _hasManipulationSignal)
                    OutlinedButton.icon(
                      onPressed: () => context.push(AppRoutes.factCheck),
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('Check a related claim'),
                    ),
                  if (!result.isDemo && !_isUrlScan && _hasManipulationSignal)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'DeepShield does not extract claims from this media. Enter text manually to search published reviews.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, height: 1.4),
                      ),
                    ),

                  // Threat details
                  _DetailCard(
                    title: 'Scan Details',
                    isDark: isDark,
                    children: [
                      _DetailRow(
                          label: 'Target',
                          value: result.target,
                          isMonospace: true,
                          isDark: isDark),
                      _DetailRow(
                          label: 'Scan Type',
                          value: result.scanType.label,
                          isDark: isDark),
                      _DetailRow(
                          label: 'Model output',
                          value: _verdict,
                          valueColor: _getPrimaryColor(isDark),
                          isDark: isDark),
                      if (!result.isDemo && _isPhotoScan)
                        _DetailRow(
                          label: 'AI-generation check',
                          value: _aiCheckStatus,
                          valueColor: _aiAssessment == 'signal_detected' ||
                                  (_aiAssessment == null &&
                                      _aiPrediction == 'ai_generated')
                              ? (isDark
                                  ? AppColors.danger
                                  : AppColors.dangerLight)
                              : null,
                          isDark: isDark,
                        ),
                      if (!result.isDemo && _isPhotoScan)
                        _DetailRow(
                          label: 'AI-generation score (not calibrated)',
                          value: result.confidencePercent,
                          valueColor: isDark
                              ? AppColors.primary
                              : AppColors.primaryLight,
                          isDark: isDark,
                        ),
                      if (!result.isDemo && _isPhotoScan) ...[
                        _DetailRow(
                          label: 'Face check',
                          value: _faceCheckStatus,
                          valueColor:
                              _faceAssessment == 'face_manipulation_signal'
                                  ? (isDark
                                      ? AppColors.danger
                                      : AppColors.dangerLight)
                                  : null,
                          isDark: isDark,
                        ),
                        if (_faceManipulationScore != null)
                          _DetailRow(
                            label: 'Face model score',
                            value:
                                '${(_faceManipulationScore! * 100).toStringAsFixed(1)}% (not calibrated)',
                            isDark: isDark,
                          ),
                        if (_facePrediction != null)
                          _DetailRow(
                            label: 'Faces analyzed',
                            value: _facePrediction == 'no_face_detected'
                                ? 'No face detected; check not run'
                                : 'Analyzed $_facesAnalyzed of $_facesDetected detected faces',
                            isDark: isDark,
                          ),
                      ],
                      if (!result.isDemo &&
                          _isVideoScan &&
                          (result.extraData?['assessment'] == null ||
                              result.extraData?['assessment'] ==
                                  'unavailable')) ...[
                        _DetailRow(
                          label: 'Video result',
                          value: result.extraData?['prediction'] as String? ??
                              'Unavailable',
                          valueColor: primaryColor,
                          isDark: isDark,
                        ),
                        _DetailRow(
                          label: 'Frames analyzed',
                          value: '${result.extraData?['frames_analyzed'] ?? 0}',
                          isDark: isDark,
                        ),
                        _DetailRow(
                          label: 'Aggregation',
                          value:
                              '${result.extraData?['aggregation_method'] ?? 'Unavailable'}',
                          isDark: isDark,
                        ),
                      ],
                      if (!result.isDemo && _isUrlScan) ...[
                        _DetailRow(
                          label: 'Threat lists',
                          value: _urlThreatTypes,
                          isDark: isDark,
                        ),
                        _DetailRow(
                          label: 'Provider',
                          value: result.extraData?['provider'] as String? ??
                              'Unavailable',
                          isDark: isDark,
                        ),
                      ],
                      if (!_isUrlScan)
                        _DetailRow(
                            label: 'Scan Time',
                            value: '${result.scanDurationMs}ms',
                            valueColor: isDark
                                ? AppColors.textSecondaryDark
                                : AppColors.textSecondaryLight,
                            isDark: isDark),
                      _DetailRow(
                          label: 'Scanned At',
                          value: DateFormat('MMM d, yyyy HH:mm')
                              .format(result.scannedAt),
                          isDark: isDark),
                    ],
                  )
                      .animate()
                      .fadeIn(delay: 200.ms)
                      .slideY(begin: 0.2, end: 0, delay: 200.ms),

                  const SizedBox(height: 16),

                  // Reasons (Explainability)
                  if (result.reasons.isNotEmpty)
                    _ReasonsCard(
                            reasons: result.reasons,
                            primaryColor: primaryColor,
                            isDark: isDark)
                        .animate()
                        .fadeIn(delay: 300.ms)
                        .slideY(begin: 0.2, end: 0, delay: 300.ms),

                  const SizedBox(height: 16),

                  // Recommendation
                  _RecommendationCard(
                          recommendation: result.recommendation,
                          primaryColor: primaryColor,
                          isDark: isDark)
                      .animate()
                      .fadeIn(delay: 400.ms)
                      .slideY(begin: 0.2, end: 0, delay: 400.ms),

                  const SizedBox(height: 32),

                  // Actions
                  Row(
                    children: [
                      Expanded(
                        child: DSButton(
                          label: 'Done',
                          onPressed: () => context.go(AppRoutes.home),
                          variant: DSButtonVariant.secondary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DSButton(
                          label: 'Full Report',
                          onPressed: () =>
                              context.push(AppRoutes.fullReport, extra: result),
                          leadingIcon: Icons.article_rounded,
                        ),
                      ),
                    ],
                  ).animate().fadeIn(delay: 500.ms),
                  const SizedBox(height: 12),
                  if (!_isUrlScan) ...[
                    DSButton(
                      label: 'Share report and media',
                      onPressed:
                          result.isDemo ? null : () => _shareReport(context),
                      variant: DSButtonVariant.secondary,
                      isFullWidth: true,
                      leadingIcon: Icons.share_outlined,
                    ).animate().fadeIn(delay: 550.ms),
                    const SizedBox(height: 6),
                    Text(
                      'Shares the original scanned file and its report with the community feed.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isDark
                            ? AppColors.textTertiaryDark
                            : AppColors.textTertiaryLight,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UrlReputationCard extends StatelessWidget {
  const _UrlReputationCard({
    required this.result,
    required this.isDark,
    required this.primaryColor,
  });

  final ScanResultModel result;
  final bool isDark;
  final Color primaryColor;

  @override
  Widget build(BuildContext context) {
    final extra = result.extraData ?? const <String, dynamic>{};
    final threatTypes = extra['threat_types'] is List
        ? (extra['threat_types'] as List).join(', ')
        : '';
    final explanation = extra['explanation'] as String? ??
        'A missing list match is not proof that the site is safe.';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: primaryColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: primaryColor.withValues(alpha: 0.24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Website reputation',
              style:
                  TextStyle(color: primaryColor, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(explanation,
              style: TextStyle(
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.textSecondaryLight,
                  fontSize: 13,
                  height: 1.45)),
          if (threatTypes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Matched lists: $threatTypes',
                style: TextStyle(
                    color: primaryColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }
}

class _LocalMediaPreview extends StatefulWidget {
  final String path;
  final bool isVideo;

  const _LocalMediaPreview({required this.path, required this.isVideo});

  @override
  State<_LocalMediaPreview> createState() => _LocalMediaPreviewState();
}

class _LocalMediaPreviewState extends State<_LocalMediaPreview> {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) _initializeVideo();
  }

  Future<void> _initializeVideo() async {
    VideoPlayerController? controller;
    try {
      controller = VideoPlayerController.file(File(widget.path));
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _loading = false;
      });
    } catch (_) {
      await controller?.dispose();
      if (mounted) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textSecondary = Theme.of(context).brightness == Brightness.dark
        ? AppColors.textSecondaryDark
        : AppColors.textSecondaryLight;
    final controller = _controller;
    final ratio = controller?.value.aspectRatio ?? 16 / 10;
    return DSCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 0, 3, 10),
            child: Text('Scanned media preview',
                style: TextStyle(
                    color: textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio:
                  ratio > 0 ? ratio.clamp(0.6, 2.2).toDouble() : 16 / 10,
              child: widget.isVideo
                  ? _videoBody(controller)
                  : Image.file(
                      File(widget.path),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _unavailable(),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _videoBody(VideoPlayerController? controller) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed || controller == null || !controller.value.isInitialized) {
      return _unavailable();
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        VideoPlayer(controller),
        Material(
          color: Colors.black26,
          child: InkWell(
            onTap: () => setState(() {
              controller.value.isPlaying
                  ? controller.pause()
                  : controller.play();
            }),
            child: Center(
              child: Icon(
                controller.value.isPlaying
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_fill_rounded,
                color: Colors.white,
                size: 54,
              ),
            ),
          ),
        ),
        Positioned(
          left: 10,
          right: 10,
          bottom: 7,
          child: VideoProgressIndicator(
            controller,
            allowScrubbing: true,
            colors: const VideoProgressColors(
              playedColor: Colors.white,
              bufferedColor: Colors.white54,
              backgroundColor: Colors.white24,
            ),
          ),
        ),
      ],
    );
  }

  Widget _unavailable() => Container(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: const Icon(Icons.perm_media_outlined, size: 34),
      );
}

class _ResultHero extends StatelessWidget {
  final Color primaryColor;
  final IconData icon;
  final String verdict;
  final String description;
  final double? confidenceScore;
  final bool isVideoScan;

  const _ResultHero({
    required this.primaryColor,
    required this.icon,
    required this.verdict,
    required this.description,
    required this.confidenceScore,
    required this.isVideoScan,
  });

  @override
  Widget build(BuildContext context) {
    final textPrimary = Theme.of(context).colorScheme.onSurface;
    final textSecondary = Theme.of(context).colorScheme.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: primaryColor.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: primaryColor.withValues(alpha: 0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: primaryColor.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: primaryColor, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(verdict,
                    style: TextStyle(
                        color: primaryColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text(description,
                    style: TextStyle(
                        color: textSecondary, fontSize: 12, height: 1.45)),
                if (confidenceScore != null) ...[
                  const SizedBox(height: 7),
                  Text(
                    '${isVideoScan ? 'Video deepfake' : 'AI-generation'} estimate: ${(confidenceScore! * 100).toStringAsFixed(1)}% · not calibrated',
                    style: TextStyle(
                        color: textPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ModelScoreCard extends StatelessWidget {
  final double score;
  final String aiCheckStatus;
  final double? faceScore;
  final String faceCheckStatus;
  final bool faceCheckWasSkipped;
  final int facesDetected;
  final int facesAnalyzed;
  final bool isDark;
  final Color primaryColor;

  const _ModelScoreCard({
    required this.score,
    required this.aiCheckStatus,
    required this.faceScore,
    required this.faceCheckStatus,
    required this.faceCheckWasSkipped,
    required this.facesDetected,
    required this.facesAnalyzed,
    required this.isDark,
    required this.primaryColor,
  });

  @override
  Widget build(BuildContext context) {
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;

    return DSCard(
      padding: const EdgeInsets.all(20),
      customBorder:
          Border.all(color: primaryColor.withValues(alpha: 0.3), width: 1.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.analytics_rounded, color: primaryColor, size: 20),
              const SizedBox(width: 10),
              Text('Model Analysis',
                  style: TextStyle(
                      color: textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700)),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'AI + FACE CHECKS',
                  style: TextStyle(
                      color: primaryColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w800),
                ),
              )
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'AI-generation check: $aiCheckStatus',
            style: TextStyle(
              color: isDark
                  ? AppColors.textSecondaryDark
                  : AppColors.textSecondaryLight,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          _MetricBar(
              label: 'AI-generated image score (not calibrated)',
              score: score,
              isDark: isDark,
              primaryColor: primaryColor),
          const SizedBox(height: 18),
          Text(
            'Face-manipulation check: $faceCheckStatus',
            style: TextStyle(
              color: isDark
                  ? AppColors.textSecondaryDark
                  : AppColors.textSecondaryLight,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          if (faceScore != null)
            _MetricBar(
              label: 'Face-manipulation score (not calibrated)',
              score: faceScore!,
              isDark: isDark,
              primaryColor: primaryColor,
            )
          else
            Text(
              faceCheckWasSkipped
                  ? 'No face was detected, so this check could not run.'
                  : facesDetected > 0
                      ? 'Analyzed $facesAnalyzed of $facesDetected detected faces.'
                      : 'A face-analysis score was not returned.',
              style: TextStyle(
                color: isDark
                    ? AppColors.textSecondaryDark
                    : AppColors.textSecondaryLight,
                fontSize: 13,
                height: 1.4,
              ),
            ),
        ],
      ),
    );
  }
}

class _VideoAnalysisCard extends StatelessWidget {
  final ScanResultModel result;
  final bool isDark;
  final Color primaryColor;

  const _VideoAnalysisCard({
    required this.result,
    required this.isDark,
    required this.primaryColor,
  });

  @override
  Widget build(BuildContext context) {
    final data = result.extraData ?? const <String, dynamic>{};
    final score = result.confidenceScore.clamp(0.0, 1.0).toDouble();
    final frames = (data['frames_analyzed'] as num?)?.toInt() ?? 0;
    final method = data['aggregation_method'] as String? ?? 'frame aggregation';
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;

    return DSCard(
      padding: const EdgeInsets.all(20),
      customBorder:
          Border.all(color: primaryColor.withValues(alpha: 0.3), width: 1.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.movie_filter_rounded, color: primaryColor, size: 21),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Video frame analysis',
                    style: TextStyle(
                        color: textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${data['prediction'] ?? 'UNKNOWN'}',
                  style: TextStyle(
                      color: primaryColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _MetricBar(
            label: 'Video deepfake score (not calibrated)',
            score: score,
            isDark: isDark,
            primaryColor: primaryColor,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _VideoMetaPill(
                icon: Icons.video_library_outlined,
                label: '$frames frames sampled',
                color: primaryColor,
                textColor: textSecondary,
              ),
              _VideoMetaPill(
                icon: Icons.functions_rounded,
                label: method,
                color: primaryColor,
                textColor: textSecondary,
              ),
              if (((data['no_face_frames'] as num?)?.toInt() ?? 0) > 0)
                _VideoMetaPill(
                  icon: Icons.face_retouching_off_rounded,
                  label:
                      '${data['no_face_frames']} frames without a detected face',
                  color: AppColors.warning,
                  textColor: textSecondary,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Only selected frames are checked. Short-lived edits between sampled frames may be missed.',
            style: TextStyle(color: textSecondary, fontSize: 13, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _VideoMetaPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final Color textColor;

  const _VideoMetaPill({
    required this.icon,
    required this.label,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.18)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label,
                  softWrap: true,
                  style: TextStyle(
                      color: textColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      );
}

class _VideoGuidanceCard extends StatelessWidget {
  final bool isDark;
  const _VideoGuidanceCard({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final text =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    return DSCard(
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded,
            color: isDark ? AppColors.warning : AppColors.warningLight,
            size: 20),
        const SizedBox(width: 10),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('How to read this result',
                style: TextStyle(
                    color: text, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text(
              'The detector scores sampled frames and combines them into a clip estimate. It does not inspect every moment, and the score is not a calibrated probability or proof.',
              style: TextStyle(color: text, fontSize: 13, height: 1.45),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _ResultGuidanceCard extends StatelessWidget {
  final bool faceCheckWasSkipped;
  final bool isDark;

  const _ResultGuidanceCard({
    required this.faceCheckWasSkipped,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final textColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    final guidance = faceCheckWasSkipped
        ? 'No face was detected, so face manipulation was not assessed. Try a sharp, well-lit original with the face visible. The missing face result does not mean the image is authentic.'
        : 'Scores are model estimates, not calibrated probabilities or proof. A model can miss edits or flag an authentic image. Check the original source before relying on this result.';

    return DSCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            faceCheckWasSkipped
                ? Icons.visibility_off_rounded
                : Icons.info_outline_rounded,
            color: isDark ? AppColors.warning : AppColors.warningLight,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  faceCheckWasSkipped
                      ? 'Face check not run'
                      : 'How to read this result',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  guidance,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoResultNotice extends StatelessWidget {
  const _DemoResultNotice();

  @override
  Widget build(BuildContext context) => const DSCard(
        child: Text(
          'No image analysis was performed. Connect the pretrained image and face models before using this result.',
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
      );
}

class _MetricBar extends StatelessWidget {
  final String label;
  final double score;
  final bool isDark;
  final Color primaryColor;

  const _MetricBar({
    required this.label,
    required this.score,
    required this.isDark,
    required this.primaryColor,
  });

  @override
  Widget build(BuildContext context) {
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    final trackColor = isDark ? Colors.white10 : Colors.black12;

    // Animate the bar width
    return LayoutBuilder(builder: (context, constraints) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500)),
              ),
              const SizedBox(width: 12),
              Text('${(score * 100).toInt()}%',
                  style: TextStyle(
                      color: primaryColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 6),
          Stack(
            children: [
              Container(
                height: 6,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: trackColor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Container(
                height: 6,
                width: constraints.maxWidth * score,
                decoration: BoxDecoration(
                  color: primaryColor,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: [
                    BoxShadow(
                        color: primaryColor.withValues(alpha: 0.5),
                        blurRadius: 4),
                  ],
                ),
              ).animate().scaleX(
                  begin: 0,
                  end: 1,
                  duration: 800.ms,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.centerLeft),
            ],
          ),
        ],
      );
    });
  }
}

class _DetailCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final bool isDark;

  const _DetailCard(
      {required this.title, required this.children, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final divider = isDark ? AppColors.dividerDark : AppColors.dividerLight;

    return DSCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded,
                  color: textPrimary.withValues(alpha: 0.5), size: 20),
              const SizedBox(width: 10),
              Text(title,
                  style: TextStyle(
                      color: textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 16),
          Divider(color: divider, height: 1),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool isMonospace;
  final bool isDark;

  const _DetailRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.isMonospace = false,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final textTertiary =
        isDark ? AppColors.textTertiaryDark : AppColors.textTertiaryLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label,
                style: TextStyle(
                    color: textTertiary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: valueColor ?? textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFamily: isMonospace ? 'monospace' : null,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReasonsCard extends StatelessWidget {
  final List<String> reasons;
  final Color primaryColor;
  final bool isDark;

  const _ReasonsCard(
      {required this.reasons,
      required this.primaryColor,
      required this.isDark});

  @override
  Widget build(BuildContext context) {
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    final icon =
        primaryColor == (isDark ? AppColors.success : AppColors.successLight)
            ? Icons.verified_user_rounded
            : Icons.warning_rounded;

    return DSCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: primaryColor, size: 20),
              const SizedBox(width: 10),
              Text('Key Indicators',
                  style: TextStyle(
                      color: textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 16),
          ...reasons.map((r) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.arrow_forward_ios_rounded,
                          color: primaryColor, size: 10),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(r,
                          style: TextStyle(
                              color: textSecondary, fontSize: 14, height: 1.4)),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  final String recommendation;
  final Color primaryColor;
  final bool isDark;

  const _RecommendationCard(
      {required this.recommendation,
      required this.primaryColor,
      required this.isDark});

  @override
  Widget build(BuildContext context) {
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;

    return DSCard(
      padding: const EdgeInsets.all(20),
      gradient: LinearGradient(
        colors: [primaryColor.withValues(alpha: 0.1), Colors.transparent],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      customBorder: Border.all(color: primaryColor.withValues(alpha: 0.2)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: primaryColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.shield_outlined, color: primaryColor, size: 22),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Action Plan',
                    style: TextStyle(
                        color: primaryColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5)),
                const SizedBox(height: 8),
                Text(
                  recommendation.isEmpty
                      ? 'No specific action required.'
                      : recommendation,
                  style: TextStyle(
                      color: textSecondary, fontSize: 14, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
