import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/scan_result_model.dart';
import '../data/model_feedback_repository.dart';

class ModelFeedbackCard extends StatefulWidget {
  const ModelFeedbackCard({super.key, required this.result});

  final ScanResultModel result;

  @override
  State<ModelFeedbackCard> createState() => _ModelFeedbackCardState();
}

class _ModelFeedbackCardState extends State<ModelFeedbackCard> {
  late final ModelFeedbackRepository _repository =
      ModelFeedbackRepository(DioClient.instance.dio);
  PhotoFeedbackStatus? _feedback;
  bool _loading = true;
  bool _imageAvailable = false;

  @override
  void initState() {
    super.initState();
    _loadFeedback();
  }

  Future<void> _loadFeedback() async {
    final path = widget.result.sourceMediaPath;
    final imageAvailable = path != null && await File(path).exists();
    PhotoFeedbackStatus? feedback;
    try {
      feedback = await _repository.getPhotoFeedback(widget.result.id);
    } on Exception {
      // Keep the correction form available if an older backend lacks this route.
    }
    if (!mounted) return;
    setState(() {
      _feedback = feedback;
      _imageAvailable = imageAvailable;
      _loading = false;
    });
  }

  Future<void> _showCorrectionForm() async {
    final path = widget.result.sourceMediaPath;
    var aiLabel = _feedback?.aiGenerationLabel ?? 'unsure';
    var faceLabel = _feedback?.faceManipulationLabel ?? 'unsure';
    var includePhoto = _feedback?.imageRetained ?? false;
    var saving = false;

    final submittedFeedback = await showDialog<PhotoFeedbackStatus>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Correct this photo result'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: aiLabel,
                  decoration: const InputDecoration(
                    labelText: 'AI-generation check',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'unsure', child: Text('Not sure')),
                    DropdownMenuItem(
                      value: 'not_ai_generated',
                      child: Text('Not AI-generated'),
                    ),
                    DropdownMenuItem(
                      value: 'ai_generated',
                      child: Text('AI-generated'),
                    ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) => setDialogState(
                            () => aiLabel = value ?? 'unsure',
                          ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: faceLabel,
                  decoration: const InputDecoration(
                    labelText: 'Face-manipulation check',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'unsure', child: Text('Not sure')),
                    DropdownMenuItem(
                      value: 'not_manipulated',
                      child: Text('No face manipulation'),
                    ),
                    DropdownMenuItem(
                      value: 'manipulated',
                      child: Text('Face manipulated'),
                    ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) => setDialogState(
                            () => faceLabel = value ?? 'unsure',
                          ),
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: includePhoto,
                  onChanged: saving || (!_imageAvailable && !includePhoto)
                      ? null
                      : (value) => setDialogState(
                            () => includePhoto = value ?? false,
                          ),
                  title: const Text('Contribute this photo for model improvement'),
                  subtitle: Text(
                    _imageAvailable
                        ? 'A copy is kept in private storage for review. No model weights change automatically.'
                        : includePhoto
                            ? 'The previously contributed copy will be retained.'
                            : 'The original photo is no longer available on this device.',
                    style: const TextStyle(fontSize: 12),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving ||
                      (aiLabel == 'unsure' && faceLabel == 'unsure')
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        final savedFeedback = await _repository.submitPhotoFeedback(
                          analysisId: widget.result.id,
                          aiGenerationLabel: aiLabel,
                          faceManipulationLabel: faceLabel,
                          includePhotoForTraining: includePhoto,
                          imagePath: _imageAvailable ? path : null,
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, savedFeedback);
                        }
                      } on Exception catch (error) {
                        setDialogState(() => saving = false);
                        if (dialogContext.mounted) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(error.toString().replaceFirst(
                                'Exception: ',
                                '',
                              )),
                            ),
                          );
                        }
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Submit correction'),
            ),
          ],
        ),
      ),
    );

    if (submittedFeedback != null && mounted) {
      setState(() => _feedback = submittedFeedback);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            submittedFeedback.imageRetained
                ? 'Correction saved; photo queued for review.'
                : 'Correction saved for review. The photo was not stored.',
          ),
        ),
      );
    }
  }

  Future<void> _removeFeedback() async {
    try {
      await _repository.deletePhotoFeedback(widget.result.id);
      await _loadFeedback();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Your correction and stored photo were removed.'),
        ),
      );
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final mutedColor = isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    final borderColor = isDark ? AppColors.dividerDark : AppColors.dividerLight;
    final reviewLabel = switch (_feedback?.reviewStatus) {
      'approved' => 'labels approved',
      'rejected' => 'labels not approved',
      _ => 'pending review',
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor.withValues(alpha: 0.65)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Help improve photo checks',
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.w700,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Correct either model check. Corrections are reviewed before they can be used for future model training.',
            style: TextStyle(color: mutedColor, height: 1.45, fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (_feedback?.submitted == true) ...[
            Text(
              'Correction $reviewLabel - '
              '${_feedback!.imageRetained ? 'photo contributed' : 'photo not stored'}',
              style: TextStyle(color: mutedColor, fontSize: 12),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : _showCorrectionForm,
                  icon: const Icon(Icons.rate_review_outlined),
                  label: Text(_feedback?.submitted == true
                      ? 'Update correction'
                      : 'Correct this result'),
                ),
              ),
              if (_feedback?.submitted == true) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Remove correction and contributed photo',
                  onPressed: _loading ? null : _removeFeedback,
                  icon: const Icon(Icons.delete_outline_rounded),
                  color: mutedColor,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
