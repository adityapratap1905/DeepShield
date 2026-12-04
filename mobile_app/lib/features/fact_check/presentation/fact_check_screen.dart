import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/ds_button.dart';
import '../../../core/widgets/ds_card.dart';
import '../../../core/widgets/ds_text_field.dart';
import '../../../models/fact_check_report_model.dart';
import '../../social/data/social_repository.dart';
import '../data/fact_check_repository.dart';

class FactCheckScreen extends ConsumerStatefulWidget {
  const FactCheckScreen({super.key});

  @override
  ConsumerState<FactCheckScreen> createState() => _FactCheckScreenState();
}

class _FactCheckScreenState extends ConsumerState<FactCheckScreen> {
  final _textController = TextEditingController();
  late final FactCheckRepository _repository;
  FactCheckReportModel? _report;
  List<FactCheckReportModel> _reports = [];
  String? _error;
  bool _checking = false;
  bool _loadingHistory = true;

  @override
  void initState() {
    super.initState();
    _repository = FactCheckRepository(DioClient.instance.dio);
    _loadHistory();
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final reports = await _repository.getReports();
      if (mounted) setState(() => _reports = reports);
    } catch (_) {
      // The text form still works when history cannot be reached.
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _checkText() async {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Enter a claim or short text to review.');
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final report = await _repository.checkText(text);
      if (!mounted) return;
      setState(() {
        _report = report;
        _reports = [report, ..._reports.where((item) => item.id != report.id)];
      });
    } catch (error) {
      if (mounted) {
        setState(
            () => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _openReport(String id) async {
    setState(() => _error = null);
    try {
      final report = await _repository.getReport(id);
      if (mounted) setState(() => _report = report);
    } catch (error) {
      if (mounted) {
        setState(
            () => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  Future<void> _deleteReport(FactCheckReportModel report) async {
    try {
      await _repository.deleteReport(report.id);
      if (!mounted) return;
      setState(() {
        _reports = _reports.where((item) => item.id != report.id).toList();
        if (_report?.id == report.id) _report = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fact-check report deleted.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(error.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _shareReport(FactCheckReportModel report) async {
    final buffer = StringBuffer('DeepShield fact-check report\n\n');
    for (final claim in report.claims.take(5)) {
      buffer
        ..writeln('Claim: ${claim.text}')
        ..writeln(
            'Published-review result: ${claim.verdict.replaceAll('_', ' ')}')
        ..writeln(claim.explanation);
      for (final source in claim.sources.take(2)) {
        buffer.writeln(
          'Source: ${source.publisher}${source.rating == null ? '' : ' (${source.rating})'} - ${source.url}',
        );
      }
      buffer.writeln();
    }
    buffer.writeln(
      'These are summaries of previously published reviews, not independent verification by DeepShield.',
    );
    final text = buffer.toString();
    final shareText =
        text.length <= 3900 ? text : '${text.substring(0, 3897)}...';
    try {
      await SocialRepository().createPost(shareText);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fact-check report shared to the feed.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final secondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    final accent = isDark ? AppColors.primary : AppColors.primaryLight;

    return Scaffold(
      backgroundColor:
          isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
      appBar: AppBar(
        title: Text('Fact check', style: TextStyle(color: foreground)),
        backgroundColor:
            isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Search previously published claim reviews. DeepShield shows publisher ratings and links; it does not independently confirm facts in this version.',
            style: TextStyle(color: secondary, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 14),
          DSTextField(
            controller: _textController,
            label: 'Claim or short text',
            hint: 'Paste a claim to check against published reviews…',
            maxLines: 5,
            maxLength: 20000,
          ),
          const SizedBox(height: 12),
          DSButton(
            label: _checking ? 'Searching reviews…' : 'Search claim reviews',
            leadingIcon:
                _checking ? Icons.hourglass_top_rounded : Icons.search_rounded,
            onPressed: _checking ? null : _checkText,
            isLoading: _checking,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _Notice(text: _error!, isDark: isDark, warning: true),
          ],
          const SizedBox(height: 12),
          _Notice(
            text:
                'When you submit a passage, sentence splitting creates candidates; it does not identify factual statements. No matching review returns “Insufficient evidence,” not “false.”',
            isDark: isDark,
          ),
          if (_report != null) ...[
            const SizedBox(height: 18),
            _ReportView(
              report: _report!,
              isDark: isDark,
              foreground: foreground,
              secondary: secondary,
              accent: accent,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => _shareReport(_report!),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share report to the community feed'),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text('Recent fact-check reports',
                    style: TextStyle(
                        color: foreground,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ),
              if (_loadingHistory)
                SizedBox(
                  width: 16,
                  height: 16,
                  child:
                      CircularProgressIndicator(strokeWidth: 2, color: accent),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_reports.isEmpty && !_loadingHistory)
            DSCard(
              child: Text('Reports you create will be saved to your account.',
                  style: TextStyle(color: secondary, fontSize: 12)),
            ),
          ..._reports.map((report) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: DSCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _openReport(report.id),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                report.claims.firstOrNull?.text ??
                                    report.submittedText
                                        .ifEmpty('Fact-check report'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: foreground,
                                    fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${report.verdict.replaceAll('_', ' ')} · ${report.claims.length} candidate${report.claims.length == 1 ? '' : 's'}',
                                style:
                                    TextStyle(color: secondary, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete report',
                        onPressed: () => _deleteReport(report),
                        icon: Icon(Icons.delete_outline_rounded,
                            color: secondary, size: 19),
                      ),
                    ],
                  ),
                ),
              )),
        ],
      ),
    );
  }
}

class _ReportView extends StatelessWidget {
  const _ReportView({
    required this.report,
    required this.isDark,
    required this.foreground,
    required this.secondary,
    required this.accent,
  });

  final FactCheckReportModel report;
  final bool isDark;
  final Color foreground;
  final Color secondary;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DSCard(
            backgroundColor: accent.withValues(alpha: isDark ? 0.12 : 0.08),
            child: Row(
              children: [
                Icon(Icons.fact_check_outlined, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Report verdict',
                          style: TextStyle(color: secondary, fontSize: 11)),
                      const SizedBox(height: 3),
                      Text(report.verdict.replaceAll('_', ' '),
                          style: TextStyle(
                              color: foreground, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (report.extractionNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(report.extractionNote,
                style: TextStyle(color: secondary, fontSize: 11, height: 1.4)),
          ],
          const SizedBox(height: 10),
          ...report.claims.map((claim) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DSCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Candidate claim',
                          style: TextStyle(color: secondary, fontSize: 10)),
                      const SizedBox(height: 4),
                      Text(claim.text,
                          style: TextStyle(
                              color: foreground, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      Text(claim.verdict.replaceAll('_', ' '),
                          style: TextStyle(
                              color: accent, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(claim.explanation,
                          style: TextStyle(
                              color: secondary, fontSize: 12, height: 1.4)),
                      const SizedBox(height: 14),
                      Text('Published reviews',
                          style: TextStyle(
                              color: foreground,
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      if (claim.sources.isEmpty)
                        Text('No review was returned for this candidate.',
                            style: TextStyle(color: secondary, fontSize: 11)),
                      ...claim.sources.map((source) => _SourceTile(
                            source: source,
                            isDark: isDark,
                            foreground: foreground,
                            secondary: secondary,
                          )),
                    ],
                  ),
                ),
              )),
        ],
      );
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.source,
    required this.isDark,
    required this.foreground,
    required this.secondary,
  });

  final FactCheckSourceModel source;
  final bool isDark;
  final Color foreground;
  final Color secondary;

  Future<void> _open(BuildContext context) async {
    final uri = Uri.tryParse(source.url);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this source link.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: InkWell(
          onTap: () => _open(context),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.035)
                  : Colors.black.withValues(alpha: 0.025),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: secondary.withValues(alpha: 0.15)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    source.title?.isNotEmpty == true
                        ? source.title!
                        : source.publisher,
                    style: TextStyle(
                        color: foreground, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(
                  '${source.publisher}${source.rating == null ? '' : ' · ${source.rating}'}',
                  style: TextStyle(color: secondary, fontSize: 10),
                ),
                const SizedBox(height: 3),
                Text(
                  source.exactMatch
                      ? 'Exact wording match · Tap to open source'
                      : 'Related wording · Not used to set the verdict · Tap to open',
                  style: TextStyle(color: secondary, fontSize: 10),
                ),
              ],
            ),
          ),
        ),
      );
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    required this.isDark,
    this.warning = false,
  });

  final String text;
  final bool isDark;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final color = warning
        ? (isDark ? AppColors.warning : AppColors.warningLight)
        : (isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
              warning
                  ? Icons.info_outline_rounded
                  : Icons.tips_and_updates_outlined,
              color: color,
              size: 18),
          const SizedBox(width: 9),
          Expanded(
              child: Text(text,
                  style: TextStyle(color: color, fontSize: 11, height: 1.4))),
        ],
      ),
    );
  }
}

extension _NonEmptyString on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
