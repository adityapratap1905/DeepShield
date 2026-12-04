import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/theme/app_colors.dart';

import '../../../core/widgets/ds_button.dart';
import '../../../core/widgets/ds_text_field.dart';

/// Checks a submitted URL against a configured reputation provider.
class UrlScannerScreen extends ConsumerStatefulWidget {
  const UrlScannerScreen({super.key});

  @override
  ConsumerState<UrlScannerScreen> createState() => _UrlScannerScreenState();
}

class _UrlScannerScreenState extends ConsumerState<UrlScannerScreen> {
  final _formKey = GlobalKey<FormState>();
  final _urlCtrl = TextEditingController();
  bool _hasInput = false;
  bool _checking = false;
  String? _error;
  Map<String, dynamic>? _result;

  @override
  void initState() {
    super.initState();
    _urlCtrl.addListener(
        () => setState(() => _hasInput = _urlCtrl.text.isNotEmpty));
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final value = _urlCtrl.text.trim();
    final hasHttpScheme =
        RegExp(r'^https?://', caseSensitive: false).hasMatch(value);
    final url = hasHttpScheme ? value : 'https://$value';
    setState(() {
      _checking = true;
      _error = null;
      _result = null;
    });
    try {
      final response = await DioClient.instance.dio.post<Map<String, dynamic>>(
        ApiConstants.securityCheckUrl,
        data: {'url': url},
      );
      if (mounted) setState(() => _result = response.data);
    } on DioException catch (error) {
      if (mounted) setState(() => _error = DioClient.parseError(error));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      _urlCtrl.text = data!.text!;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? AppColors.primary : AppColors.primaryLight;
    final background =
        isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;

    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('URL Scanner',
            style: TextStyle(
                color: textPrimary, fontWeight: FontWeight.w700, fontSize: 20)),
      ),
      body: Stack(
        children: [
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 24),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      const SizedBox(height: 24),

                      // Icon
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: primary.withValues(alpha: 0.1),
                          border: Border.all(
                            color: primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child:
                            Icon(Icons.link_rounded, color: primary, size: 38),
                      )
                          .animate()
                          .scale(duration: 400.ms, curve: Curves.elasticOut),

                      const SizedBox(height: 24),

                      // Title / status
                      Text(
                        'Enter URL to Scan',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Check the submitted URL against known phishing, malware, and unwanted software lists.',
                        style: TextStyle(
                            color: textSecondary, fontSize: 14, height: 1.5),
                        textAlign: TextAlign.center,
                      ),

                      const SizedBox(height: 36),

                      // URL Input
                      DSTextField(
                        label: 'URL',
                        hint: 'https://example.com',
                        controller: _urlCtrl,
                        keyboardType: TextInputType.url,
                        prefixIcon: Icons.language_rounded,
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) => _scan(),
                        suffix: TextButton(
                          onPressed: _paste,
                          child: Text('Paste',
                              style: TextStyle(color: primary, fontSize: 13)),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Please enter a URL';
                          }
                          final url = v.trim();
                          // Allow http/https or bare domains
                          final hasHttpScheme = RegExp(
                            r'^https?://',
                            caseSensitive: false,
                          ).hasMatch(url);
                          final withScheme =
                              hasHttpScheme ? url : 'https://$url';
                          if (!AppConstants.urlRegex.hasMatch(withScheme)) {
                            return 'Please enter a valid URL';
                          }
                          return null;
                        },
                      ).animate().fadeIn(delay: 200.ms),

                      const SizedBox(height: 28),

                      DSButton(
                        label: _checking
                            ? 'Checking URL…'
                            : 'Check URL reputation',
                        onPressed: !_hasInput || _checking ? null : _scan,
                        isLoading: _checking,
                        isFullWidth: true,
                        leadingIcon: Icons.radar_rounded,
                      ).animate().fadeIn(delay: 300.ms),

                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        _ResultCard(
                          color: AppColors.warning,
                          title: 'Check unavailable',
                          message: _error!,
                        ),
                      ],
                      if (_result != null) ...[
                        const SizedBox(height: 16),
                        _ResultCard(
                          color: _result!['verdict'] == 'listed_threat'
                              ? AppColors.danger
                              : primary,
                          title: _result!['verdict'] == 'listed_threat'
                              ? 'Threat list match'
                              : 'No list match returned',
                          message: '${_result!['explanation'] ?? ''}',
                          detail:
                              (_result!['threat_types'] as List? ?? const [])
                                  .map((item) =>
                                      item.toString().replaceAll('_', ' '))
                                  .join(', '),
                        ),
                      ],

                      const SizedBox(height: 14),
                      Text(
                        'The URL is sent to the configured reputation provider. DeepShield stores only its host in your scan history. A missing match does not prove a site is safe.',
                        style: TextStyle(
                            color: textSecondary, fontSize: 12, height: 1.45),
                        textAlign: TextAlign.center,
                      ),

                      // Example URLs
                      const SizedBox(height: 28),
                      _ExampleUrls(onTap: (url) {
                        _urlCtrl.text = url;
                      }),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExampleUrls extends StatelessWidget {
  final void Function(String) onTap;
  const _ExampleUrls({required this.onTap});

  static const _examples = [
    'https://example.com',
    'https://www.wikipedia.org',
    'https://www.google.com',
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Try an example',
          style: TextStyle(color: AppColors.textSecondaryDark, fontSize: 13),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _examples
              .map((url) => GestureDetector(
                    onTap: () => onTap(url),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.cardDark,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.cardBorderDark),
                      ),
                      child: Text(
                        url
                            .replaceAll('https://', '')
                            .replaceAll('http://', ''),
                        style: const TextStyle(
                            color: AppColors.textSecondaryDark, fontSize: 12),
                      ),
                    ),
                  ))
              .toList(),
        ),
      ],
    ).animate().fadeIn(delay: 400.ms);
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.color,
    required this.title,
    required this.message,
    this.detail,
  });

  final Color color;
  final String title;
  final String message;
  final String? detail;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(color: color, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(message,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 13,
                    height: 1.45)),
            if (detail?.isNotEmpty == true) ...[
              const SizedBox(height: 7),
              Text('Matched lists: $detail',
                  style: TextStyle(color: color, fontSize: 12)),
            ],
          ],
        ),
      );
}
